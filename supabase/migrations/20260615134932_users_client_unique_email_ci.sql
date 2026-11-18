-- Empêche deux utilisateurs d'avoir le même e-mail (insensible à la casse),
-- quel que soit le type d'utilisateur. (auth.users garantit déjà l'unicité au
-- login ; on la renforce sur la table de profil Users_Client.)
create unique index if not exists users_client_email_unique_ci
  on public."Users_Client" (lower(email));
