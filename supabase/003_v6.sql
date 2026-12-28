alter table public.rooms alter column teams type smallint using case when teams then 2 else 0 end;
alter table public.rooms add constraint rooms_teams_check check(teams in(0,2,3,4)), add column theme text not null default 'tout';
alter table public.players drop constraint players_team_check, add constraint players_team_check check(team between 0 and 3);
create function private.fit_team() returns trigger language plpgsql security definer set search_path='' as $$
begin new.team:=new.team % greatest((select teams from public.rooms where id=new.room_id),1); return new; end $$;
create trigger fit_team before insert or update of team on public.players for each row execute function private.fit_team();

create function private.theme(ref text) returns text language sql immutable set search_path='' as $$
 with b as(select array_position(string_to_array('Genèse,Exode,Lévitique,Nombres,Deutéronome,Josué,Juges,Ruth,1 Samuel,2 Samuel,1 Rois,2 Rois,1 Chroniques,2 Chroniques,Esdras,Néhémie,Esther,Job,Psaume,Proverbes,Ecclésiaste,Chant de Salomon,Isaïe,Jérémie,Lamentations,Ézékiel,Daniel,Osée,Joël,Amos,Abdias,Jonas,Michée,Nahum,Habacuc,Sophonie,Aggée,Zacharie,Malachie,Matthieu,Marc,Luc,Jean,Actes,Romains,1 Corinthiens,2 Corinthiens,Galates,Éphésiens,Philippiens,Colossiens,1 Thessaloniciens,2 Thessaloniciens,1 Timothée,2 Timothée,Tite,Philémon,Hébreux,Jacques,1 Pierre,2 Pierre,1 Jean,2 Jean,3 Jean,Jude,Révélation',','),
  regexp_replace(replace(split_part(ref,' · ',1),'Psaumes','Psaume'),' \d+.*$','')) n)
 select case when ref='Jeu des sons' then 'animaux' when ref like '%ordre des livres%' or n is null then 'jeux' when n=1 then 'genese' when n<=8 then 'moise' when n<=39 then 'rois' else 'jesus' end from b $$;

drop function public.create_room(int,int,boolean);
create function public.create_room(p_total int,p_seconds int,p_teams int,p_theme text) returns uuid language plpgsql security definer set search_path='' as $$
declare v uuid; c text; begin
 if not exists(select 1 from private.parents where user_id=auth.uid()) then raise exception 'compte parent requis'; end if;
 update public.rooms set status='ended' where expires_at<now() and status<>'ended';
 loop c:=(100000+floor(random()*900000))::int::text; exit when not exists(select 1 from public.rooms where code=c and status<>'ended'); end loop;
 insert into public.rooms(code,host_id,total,seconds,teams,theme) values(c,auth.uid(),p_total,p_seconds,p_teams,p_theme) returning id into v;
 insert into public.room_questions(room_id,round,age_group,question_id)
  select v,row_number() over(partition by age_group order by random())-1,age_group,id from
   (select q.id,q.age_group,row_number() over(partition by q.age_group order by (p_theme<>'tout' and private.theme(q.reference)=p_theme) desc,
     (select count(*) from public.room_questions x where x.question_id=q.id),random()) n from public.questions q) t where n<=p_total;
 return v; end $$;
revoke execute on function public.create_room(int,int,int,text) from public,anon;
grant execute on function public.create_room(int,int,int,text) to authenticated;
