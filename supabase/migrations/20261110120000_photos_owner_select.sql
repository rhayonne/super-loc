-- Bucket `photos` : le propriétaire d'un fichier ne pouvait pas le SUPPRIMER.
--
-- L'API Storage lit l'objet (SELECT soumis à la RLS) avant de le supprimer.
-- Depuis le retrait de `photos_public_read` (anti-listing), il n'existait plus
-- AUCUNE politique SELECT sur ce bucket → `remove()` du SDK renvoyait `[]`
-- sans rien supprimer (et `DELETE /object/...` → 403 « Access denied ») :
-- chaque photo retirée d'une annonce restait orpheline dans le stockage.
--
-- Correctif : SELECT limité au dossier du propriétaire
-- (`<folder>/<auth.uid()>/…`, même règle que l'INSERT/DELETE). Le listing
-- public reste fermé ; la lecture publique passe toujours par
-- `/object/public/…`, qui ne dépend pas de la RLS.

drop policy if exists photos_owner_select on storage.objects;

create policy photos_owner_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'photos'
    and (storage.foldername(name))[2] = (select auth.uid()::text)
  );
