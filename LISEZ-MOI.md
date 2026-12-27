# La grande aventure en famille — mini-site de quiz

Site web statique en français, responsive téléphone/tablette/ordinateur. Il comprend :
- mode solo sur un seul écran ;
- mode multijoueur en direct avec code de salle (Supabase Realtime) ;
- profils par surnom, questions par tranche d'âge, score et classement ;
- interface accessible aux enfants qui ne savent pas encore lire (lecture à voix haute par un adulte).

## 1. Tester immédiatement
Ouvrir `index.html` dans un navigateur. Le mode « Jouer sur un seul écran » fonctionne sans compte ni serveur.

## 2. Activer le multijoueur gratuit avec Supabase
Le mode multi nécessite un projet Supabase (offre gratuite suffisante pour une petite partie familiale).

1. Créer un projet sur https://supabase.com/
2. Dans **Project Settings → API**, copier `Project URL` et la clé `anon` / `publishable`.
3. Dans `index.html`, remplacer :
   - `VOTRE_URL_SUPABASE` par l'URL du projet ;
   - `VOTRE_CLE_ANON` par la clé publique anon/publishable.
4. Dans Supabase → **SQL Editor**, exécuter le SQL ci-dessous.
5. Dans Supabase → **Database → Replication / Realtime**, vérifier que Realtime est activé. Les canaux publics sont utilisés par cette démo.
6. Recharger le site sur tous les appareils. L'hôte crée une salle et partage le code à 6 chiffres.

```sql
-- Autorise les clients anon à utiliser les messages Broadcast Realtime.
-- À réserver à une salle familiale de démonstration : les messages ne sont pas privés.
create policy "quiz family broadcast read"
on realtime.messages for select
to anon
using (true);

create policy "quiz family broadcast send"
on realtime.messages for insert
to anon
with check (true);
```

Si les politiques existent déjà, ne pas les recréer. Pour un déploiement public durable, ajouter une authentification, limiter les abus et sécuriser les salons.

## 3. Publier gratuitement avec GitHub Pages
1. Créer un dépôt GitHub et y déposer `index.html`.
2. Aller dans **Settings → Pages**.
3. Choisir **Deploy from a branch**, branche `main`, dossier `/root`.
4. GitHub fournit une adresse `https://<pseudo>.github.io/<depot>/`.

Le fichier `index.html` charge la bibliothèque Supabase depuis jsDelivr : une connexion internet est nécessaire au mode multijoueur.

## Notes importantes
- Le mode multi est une première version familiale, sans compte joueur. Ne pas utiliser de données personnelles ; utiliser des surnoms.
- Le code de salle n'est pas un mécanisme de sécurité. Toute personne connaissant le code peut tenter de rejoindre.
- Le score et les réponses sont conservés en mémoire par l'hôte pendant la session. Si l'hôte ferme la page, la partie s'arrête.
- Les questions sont un premier corpus de démonstration. Certaines questions d'observation ont été reformulées comme activités génériques ; elles ne doivent pas être présentées comme des citations exactes des articles. Vérifier les publications sources avant une édition finale.
