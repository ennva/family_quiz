# Installation V5
1. Supabase > SQL Editor : exécuter `supabase/001_v5.sql`, puis `prive/002_questions.sql` (ne jamais publier ce second fichier).
2. Authentication : activer « Anonymous sign-ins » ; créer le compte parent (Users > Add user), puis l’autoriser dans SQL Editor : `insert into private.parents select id from auth.users where email='VOTRE_EMAIL';`
3. Realtime > Settings : désactiver « Allow public access ».
4. GitHub > Settings > Secrets and variables > Actions : `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`.
5. GitHub > Settings > Pages > Source : « GitHub Actions ». Puis pousser les fichiers sur `main`.
