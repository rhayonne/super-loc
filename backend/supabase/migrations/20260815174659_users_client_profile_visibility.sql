-- Préférences d'affichage du profil (« ce que l'autre partie voit »).
--
-- Contexte : depuis la refonte « Messages », chaque partie d'une demande de
-- contact peut ouvrir la fiche de profil de l'autre (RLS
-- users_client_select_demande_counterpart). Jusque-là le locataire livrait
-- nom + âge + téléphone + e-mail sans choix possible, et le propriétaire
-- n'exposait que son nom. On rend cela symétrique et choisi : chacun décide,
-- dans « Mon Profil », quels champs apparaissent dans sa fiche.
--
-- Portée : préférence d'AFFICHAGE, pas une barrière de confidentialité. La RLS
-- autorise déjà chaque partie à lire la ligne de l'autre.
--
-- Défaut '{}'::jsonb = tout visible : le client retombe sur les défauts pour
-- toute clé absente (ProfileVisibility.fromJson).

alter table public."Users_Client"
  add column if not exists profile_visibility jsonb not null default '{}'::jsonb;

comment on column public."Users_Client".profile_visibility is
  'Champs du profil que l''utilisateur accepte de montrer à l''autre partie (clés : age, phone, email ; booléens ; clé absente = visible).';

alter table public."Users_Client"
  drop constraint if exists users_client_profile_visibility_shape;

-- Garde-fou : objet JSON, uniquement les 3 clés connues, uniquement des
-- booléens. Écrit en expression pure (pas de sous-requête : interdit dans un
-- CHECK) — « retirer les clés autorisées doit donner un objet vide ».
alter table public."Users_Client"
  add constraint users_client_profile_visibility_shape check (
    jsonb_typeof(profile_visibility) = 'object'
    and (profile_visibility - 'age' - 'phone' - 'email') = '{}'::jsonb
    and (profile_visibility -> 'age'   is null or jsonb_typeof(profile_visibility -> 'age')   = 'boolean')
    and (profile_visibility -> 'phone' is null or jsonb_typeof(profile_visibility -> 'phone') = 'boolean')
    and (profile_visibility -> 'email' is null or jsonb_typeof(profile_visibility -> 'email') = 'boolean')
  );
