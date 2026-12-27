# Quiz en famille : vérification V4 et cahier des charges V5

27 décembre 2026

## Verdict

La V4 **n’est pas entièrement conforme** au cahier de réalisation V2. Elle convient à une partie entre proches de confiance, mais les exigences de sécurité et de reprise ne sont pas remplies. La V5 ci-dessous corrige ces écarts.

Méthode : lecture du code et simulation. Rien n’a été testé avec un vrai projet Supabase, plusieurs téléphones ou la page publiée. Dans le fichier vérifié, `SUPABASE_URL` et `SUPABASE_ANON_KEY` sont vides.

## Vérification des critères de qualité

| Critère V2 | État | Constat |
| --- | --- | --- |
| Deux appareils dans la même salle | À tester | Codé, jamais essayé en conditions réelles |
| Une réponse par joueur et par question | Conforme | La dernière réponse remplace la précédente, comme demandé en V3 |
| Scores non modifiables depuis le navigateur | **Non conforme** | Scores calculés chez le parent, canal public, identité d’un joueur falsifiable |
| Retour après une perte de connexion | Partiel | Le joueur peut revenir ; actualiser la page du parent détruit la partie |
| Salle expirée non réutilisable | **Non conforme** | Aucune expiration ni contrôle de code en double |
| Réponses invisibles avant la fin | **Non conforme** | La bonne réponse est envoyée aux téléphones dès la question |
| Bébé sans chronomètre ni pénalité | Conforme | Vérifié par simulation |
| Petit écran | À tester | Mise en page adaptative présente |
| Fonctionnement sans synthèse vocale | Conforme | À la lecture du code |

## Vérification des fonctionnalités

**Présent :** code à 6 chiffres, 9 avatars, mode individuel, contrôle par le parent, mode bébé avec audio et images, questions par âge, sons, confettis, classement, liens bibliques.

**Partiel ou absent :**

- Deux équipes seulement, sans réponse collective.
- Un seul chronomètre par partie (10, 20, 30 ou 60 s), au lieu de durées par âge.
- Coupure du son, sans réglage de volume ; pas de vrais cris d’animaux.
- Pas de choix du thème, ni de difficulté progressive.
- Références affichées, mais plus d’explication après la réponse.
- Illustrations limitées aux emojis.
- Un seul fichier : pas de modules, de fichiers JSON, de documentation ni de dossier Supabase.

Un risque non prévu en V2 : un message falsifié sur le canal public pourrait injecter du code dans la page des joueurs.

## V5 : objectifs et périmètre

1. Authentifier le parent sans imposer de compte aux joueurs.
2. Sortir toute la configuration du dépôt GitHub.
3. Stocker salles, joueurs, questions et scores dans Postgres.
4. Faire de la base la seule source de vérité, avec synchronisation en temps réel.

Les acquis de la V4 sont conservés : modes par âge, 8, 12 ou 19 questions, changement de réponse pendant le chronomètre, mode bébé, équipes, sons, liens bibliques.

## Authentification

| Rôle | Méthode | Droits |
| --- | --- | --- |
| Parent | E-mail et mot de passe (Supabase Auth) | Créer, lancer, révéler, terminer ses propres salles |
| Joueur | Connexion anonyme Supabase, sans formulaire | Rejoindre, modifier son profil, répondre |
| Un seul écran | Aucune | Jeu hors ligne avec une banque locale réduite |

- Les inscriptions de parents sont fermées après la création des comptes de la famille.
- Un joueur anonyme reçoit le rôle `authenticated` : chaque fonction vérifie donc qu’il est bien l’hôte ou un membre de la salle.
- La session est conservée par le navigateur pour permettre la reprise.
- Un CAPTCHA et une limite de tentatives protègent la connexion anonyme et la saisie du code.

## Gestion de la configuration et des secrets

**Limite à accepter :** un site statique ne peut pas cacher l’URL ni la clé publique. Le navigateur en a besoin, et tout visiteur peut les lire. On peut les tenir hors du dépôt, pas les rendre invisibles. La protection vient des règles de la base.

**Migration urgente :** Supabase annonce la [dépréciation des clés `anon` et `service_role` d’ici fin 2026](https://supabase.com/docs/guides/getting-started/migrating-to-new-api-keys). La V5 utilise la clé publiable `sb_publishable_…`, avec une version récente et fixe de `supabase-js`.

| Valeur | Emplacement | Dans le navigateur |
| --- | --- | --- |
| `SUPABASE_URL` | Secrets GitHub Actions | Oui |
| `SUPABASE_PUBLISHABLE_KEY` | Secrets GitHub Actions | Oui |
| Clé secrète `sb_secret_…` | Non utilisée par le jeu | Jamais |
| Mot de passe de la base | Gestionnaire de mots de passe | Jamais |

- Le workflow de déploiement génère `config.js` à partir des secrets, puis publie le site. GitHub Pages doit être réglé sur la source « GitHub Actions ».
- Le dépôt contient seulement `config.example.js` ; `config.js` figure dans `.gitignore`.
- Le déploiement échoue si une valeur manque ou si une clé secrète est détectée.

## Schéma de base de données

```sql
create schema private;

create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  code char(6) not null,
  host_id uuid not null references auth.users on delete cascade,
  status text not null default 'lobby'
    check (status in ('lobby','question','reveal','ended')),
  round smallint not null default 0,
  total smallint not null check (total in (8,12,19)),
  seconds smallint not null default 20 check (seconds between 10 and 60),
  teams boolean not null default false,
  deadline timestamptz,
  version bigint not null default 0,
  expires_at timestamptz not null default now() + interval '4 hours'
);
create unique index on public.rooms (code) where status <> 'ended';

create table public.players (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  nickname text not null check (char_length(nickname) between 1 and 12),
  avatar text not null,
  age_group text not null check (age_group in ('bebe','enfant','expert')),
  team smallint check (team in (0,1)),
  score int not null default 0,
  unique (room_id, user_id)
);

create table public.questions (
  id bigint generated always as identity primary key,
  age_group text not null check (age_group in ('bebe','enfant','expert')),
  prompt text not null,
  choices jsonb not null check (jsonb_array_length(choices) = 3),
  reference text,
  explanation text
);

create table private.answer_keys (
  question_id bigint primary key references public.questions on delete cascade,
  correct smallint not null check (correct between 0 and 2)
);

create table public.room_questions (
  room_id uuid references public.rooms on delete cascade,
  round smallint,
  age_group text,
  question_id bigint not null references public.questions,
  primary key (room_id, round, age_group)
);

create table public.answers (
  room_id uuid references public.rooms on delete cascade,
  round smallint,
  player_id uuid references public.players on delete cascade,
  choice smallint not null check (choice between 0 and 2),
  updated_at timestamptz not null default now(),
  primary key (room_id, round, player_id)
);

alter table public.rooms enable row level security;
alter table public.players enable row level security;
alter table public.questions enable row level security;
alter table public.room_questions enable row level security;
alter table public.answers enable row level security;
alter table private.answer_keys enable row level security;
```

Aucune politique n’autorise l’accès direct à ces tables. Tout passe par des fonctions `security definer`, avec `search_path` vide, qui vérifient `auth.uid()`.

| Fonction | Appelant | Effet |
| --- | --- | --- |
| `create_room` | Parent non anonyme | Crée le code et tire les questions |
| `join_room` | Joueur | Ajoute ou met à jour son profil, âge compris ; 20 joueurs maximum |
| `leave_room` | Joueur | Le retire du salon |
| `start_round` | Hôte | Passe à la question et fixe l’échéance |
| `submit_answer` | Joueur | Enregistre ou remplace sa réponse avant l’échéance ; sans limite pour les bébés tant que la manche est ouverte |
| `reveal_round` | Hôte | Calcule les scores une seule fois et révèle |
| `get_state` | Membre | Renvoie l’état filtré selon le rôle et la phase |

## Synchronisation dynamique

1. Une action appelle une fonction de la base.
2. La transaction augmente `rooms.version`.
3. Un déclencheur envoie, avec `realtime.send`, un signal sur le canal privé `room:{id}` : version seulement, sans réponse ni score.
4. Chaque appareil appelle `get_state` et ignore toute version plus ancienne.

- Une politique sur `realtime.messages` réserve l’écoute aux membres ; les navigateurs n’ont pas le droit d’émettre.
- `get_state` renvoie aussi l’heure du serveur, pour aligner les chronomètres.
- Après une reconnexion, un retour d’arrière-plan ou une actualisation, l’appareil recharge l’état, parent compris.
- Si le temps réel est coupé, l’appareil interroge la base toutes les 3 secondes et affiche « Reconnexion… ».
- À la fin du temps, l’appareil du parent demande la révélation ; si sa page est fermée, la partie attend son retour.
- Une salle expirée refuse toute action.

## Questions et contenu

- Migrer la banque vers la base, avec au moins 100 questions par âge et une explication par question biblique.
- Relire chaque question et indiquer sa source : article vérifié, récit biblique ou jeu d’observation.
- Terminer la lecture des articles non encore exploités.
- Ne pas publier les réponses dans le dépôt public : importer la banque en ligne depuis un fichier privé. La banque hors ligne reste visible.

## Fichiers attendus

```plaintext
index.html
css/style.css
js/app.js  js/api.js  js/sync.js  js/audio.js
js/config.example.js
data/solo.json
supabase/migrations/001_schema.sql
supabase/migrations/002_functions_rls.sql
.github/workflows/deploy.yml
.gitignore
LISEZ-MOI.md
```

## Critères d’acceptation

- Un visiteur non connecté ne peut pas créer de salle.
- Un joueur ne peut lire ni les bonnes réponses avant révélation ni les données d’une autre salle.
- Toute écriture directe dans les tables est refusée.
- Changer d’âge met à jour le profil et la question.
- Une réponse peut changer jusqu’à l’échéance, pas après.
- Un double appel à `reveal_round` ne double pas les points.
- L’actualisation du parent ou d’un joueur reprend la partie au même point.
- Trois appareils affichent le même état en moins de 2 secondes sur un réseau normal.
- Le dépôt ne contient ni URL, ni clé, ni mot de passe.
- Les tests V2 non encore faits (deux appareils, petit écran) réussissent sur la page publiée.

## Plan de réalisation

| Phase | Livrable | Validation |
| --- | --- | --- |
| 1 | Secrets, déploiement, clé publiable | Site publié sans valeur dans le dépôt |
| 2 | Schéma, RLS et fonctions | Tests d’accès refusés réussis |
| 3 | Authentification | Parent et joueur anonyme fonctionnels |
| 4 | Synchronisation | Reprise après coupure |
| 5 | Banque de questions | Relecture terminée |
| 6 | Écarts V2 : volume, durées par âge, explications | Essai en famille |

À confirmer avant réalisation : équipes à plus de deux, choix du thème et vrais sons d’animaux sont proposés pour une version ultérieure.
