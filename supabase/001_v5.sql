create schema if not exists private;
create table public.rooms(id uuid primary key default gen_random_uuid(),code char(6) not null,host_id uuid not null references auth.users on delete cascade,
 status text not null default 'lobby' check(status in('lobby','question','reveal','ended')),round smallint not null default 0,total smallint not null check(total in(8,12,19)),
 seconds smallint not null check(seconds between 10 and 60),teams boolean not null,deadline timestamptz,version bigint not null default 1,expires_at timestamptz not null default now()+interval '4 hours');
create unique index on public.rooms(code) where status<>'ended';
create table public.players(id uuid primary key default gen_random_uuid(),room_id uuid not null references public.rooms on delete cascade,user_id uuid not null references auth.users on delete cascade,
 nickname text not null check(char_length(nickname) between 1 and 12),avatar text not null check(avatar in('🦁','🦒','🐼','🐘','🐵','🦓','🐰','🐻','🦜')),
 age_group text not null check(age_group in('bebe','enfant','expert')),team smallint not null check(team in(0,1)),score int not null default 0,unique(room_id,user_id));
create table public.questions(id bigint generated always as identity primary key,age_group text not null check(age_group in('bebe','enfant','expert')),prompt text not null,choices jsonb not null check(jsonb_array_length(choices)=3),reference text,explanation text);
create table private.answer_keys(question_id bigint primary key references public.questions on delete cascade,correct smallint not null check(correct between 0 and 2));
create table public.room_questions(room_id uuid references public.rooms on delete cascade,round smallint,age_group text,question_id bigint not null references public.questions,primary key(room_id,round,age_group));
create table public.answers(room_id uuid references public.rooms on delete cascade,round smallint,player_id uuid references public.players on delete cascade,choice smallint not null check(choice between 0 and 2),updated_at timestamptz not null default now(),primary key(room_id,round,player_id));
create table private.attempts(user_id uuid,at timestamptz default now());
create table private.parents(user_id uuid primary key references auth.users on delete cascade);
alter table public.rooms enable row level security;
alter table public.players enable row level security;
alter table public.questions enable row level security;
alter table public.room_questions enable row level security;
alter table public.answers enable row level security;
alter table private.answer_keys enable row level security;

create function private.room(p uuid,p_host boolean) returns public.rooms language plpgsql security definer set search_path='' as $$
declare r public.rooms; begin
 select * into r from public.rooms where id=p and expires_at>now() for update;
 if r.id is null or auth.uid() is null or (p_host and r.host_id<>auth.uid()) then raise exception 'salle indisponible'; end if;
 return r; end $$;
create function private.touch(p uuid) returns void language plpgsql security definer set search_path='' as $$
declare v bigint; begin
 update public.rooms set version=version+1 where id=p returning version into v;
 perform realtime.send(jsonb_build_object('v',v),'v','room:'||p,true); end $$;
create function private.is_member(p uuid) returns boolean language sql security definer set search_path='' as $$
 select exists(select 1 from public.rooms where id=p and host_id=auth.uid()) or exists(select 1 from public.players where room_id=p and user_id=auth.uid()) $$;

create function public.create_room(p_total int,p_seconds int,p_teams boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare v uuid; c text; begin
 if not exists(select 1 from private.parents where user_id=auth.uid()) then raise exception 'compte parent requis'; end if;
 update public.rooms set status='ended' where expires_at<now() and status<>'ended';
 loop c:=(100000+floor(random()*900000))::int::text; exit when not exists(select 1 from public.rooms where code=c and status<>'ended'); end loop;
 insert into public.rooms(code,host_id,total,seconds,teams) values(c,auth.uid(),p_total,p_seconds,p_teams) returning id into v;
 insert into public.room_questions(room_id,round,age_group,question_id)
  select v,n-1,age_group,id from (select q.id,q.age_group,row_number() over(partition by q.age_group order by (select count(*) from public.room_questions x where x.question_id=q.id),random()) n from public.questions q) t where n<=p_total;
 return v; end $$;

create function public.join_room(p_code text,p_nick text,p_avatar text,p_age text,p_team int) returns uuid language plpgsql security definer set search_path='' as $$
declare r public.rooms; old public.players; begin
 if auth.uid() is null then raise exception 'connexion requise'; end if;
 if (select count(*) from private.attempts where user_id=auth.uid() and at>now()-interval '10 minutes')>=20 then return null; end if;
 insert into private.attempts(user_id) values(auth.uid());
 select * into r from public.rooms where code=p_code and status<>'ended' and expires_at>now() for update;
 if r.id is null then return null; end if;
 select * into old from public.players where room_id=r.id and user_id=auth.uid();
 if old.id is null and (select count(*) from public.players where room_id=r.id)>=20 then raise exception 'salle pleine'; end if;
 insert into public.players(room_id,user_id,nickname,avatar,age_group,team) values(r.id,auth.uid(),p_nick,p_avatar,p_age,p_team)
  on conflict(room_id,user_id) do update set nickname=excluded.nickname,avatar=excluded.avatar,age_group=excluded.age_group,team=excluded.team;
 if old.age_group<>p_age then delete from public.answers where player_id=old.id and round=r.round; end if;
 perform private.touch(r.id); return r.id; end $$;

create function public.leave_room(p_room uuid) returns void language plpgsql security definer set search_path='' as $$
declare r public.rooms:=private.room(p_room,false); begin
 if r.status='lobby' then delete from public.players where room_id=p_room and user_id=auth.uid(); perform private.touch(p_room); end if; end $$;

create function public.start_round(p_room uuid) returns void language plpgsql security definer set search_path='' as $$
declare r public.rooms:=private.room(p_room,true); n int; begin
 if r.status not in('lobby','reveal') then return; end if;
 n:=case when r.status='lobby' then 0 else r.round+1 end;
 if n>=r.total then update public.rooms set status='ended' where id=p_room;
 else update public.rooms set status='question',round=n,deadline=now()+make_interval(secs=>r.seconds) where id=p_room; end if;
 perform private.touch(p_room); end $$;

create function public.submit_answer(p_room uuid,p_choice int) returns void language plpgsql security definer set search_path='' as $$
declare r public.rooms:=private.room(p_room,false); p public.players; begin
 select * into p from public.players where room_id=p_room and user_id=auth.uid();
 if p.id is null or r.status<>'question' or (p.age_group<>'bebe' and now()>r.deadline+interval '1.5 seconds') then return; end if;
 insert into public.answers(room_id,round,player_id,choice) values(p_room,r.round,p.id,p_choice)
  on conflict(room_id,round,player_id) do update set choice=excluded.choice,updated_at=now();
 perform private.touch(p_room); end $$;

create function public.reveal_round(p_room uuid) returns void language plpgsql security definer set search_path='' as $$
declare r public.rooms:=private.room(p_room,true); begin
 if r.status<>'question' then return; end if;
 update public.players p set score=p.score+case when p.age_group='bebe' then 100
   when a.choice=k.correct then 100+round(50*greatest(0,extract(epoch from r.deadline-a.updated_at))/r.seconds)::int else 0 end
  from public.answers a,public.room_questions q,private.answer_keys k
  where a.room_id=p_room and a.round=r.round and a.player_id=p.id and q.room_id=p_room and q.round=r.round and q.age_group=p.age_group and k.question_id=q.question_id;
 update public.rooms set status='reveal' where id=p_room; perform private.touch(p_room); end $$;

create function public.get_state(p_room uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare r public.rooms; me public.players; h boolean; begin
 select * into r from public.rooms where id=p_room and expires_at>now();
 if r.id is null or not coalesce(private.is_member(p_room),false) then raise exception 'salle indisponible'; end if;
 h:=r.host_id=auth.uid(); select * into me from public.players where room_id=p_room and user_id=auth.uid();
 return jsonb_build_object('v',r.version,'host',h,'me',case when h then null else me.id end,'code',r.code,'r',r.round,'n',r.total,'sec',r.seconds,'teams',r.teams,'m',(r.round*7)%19,
  'phase',case r.status when 'question' then 'q' when 'ended' then 'end' else r.status end,
  'left',greatest(0,coalesce(extract(epoch from r.deadline-now())*1000,0)),
  'players',coalesce((select jsonb_agg(jsonb_build_object('id',id,'n',nickname,'a',avatar,'l',age_group,'t',team,'s',score)) from public.players where room_id=p_room),'[]'),
  'cur',coalesce((select jsonb_object_agg(q.age_group,jsonb_build_array(q.prompt,q.choices,case when h or r.status='reveal' then k.correct end,q.reference))
    from public.room_questions x join public.questions q on q.id=x.question_id join private.answer_keys k on k.question_id=q.id
    where x.room_id=p_room and x.round=r.round and r.status in('question','reveal') and (h or x.age_group=me.age_group)),'{}'),
  'ans',coalesce((select jsonb_object_agg(player_id,jsonb_build_object('c',choice)) from public.answers where room_id=p_room and round=r.round and (h or player_id=me.id)),'{}'));
end $$;

revoke execute on all functions in schema public from public,anon;
grant execute on function public.create_room,public.join_room,public.leave_room,public.start_round,public.submit_answer,public.reveal_round,public.get_state to authenticated;
revoke execute on all functions in schema private from public;
grant usage on schema private to authenticated;
grant execute on function private.is_member to authenticated;
create policy "membres de la salle" on realtime.messages for select to authenticated
 using(case when realtime.topic() like 'room:%' then private.is_member(split_part(realtime.topic(),':',2)::uuid) else false end);
