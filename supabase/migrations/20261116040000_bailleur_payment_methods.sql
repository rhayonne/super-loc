-- =============================================================================
-- RPC bailleur_payment_methods(p_edl_id) — ticket W2-3 (Leantime #82)
-- =============================================================================
-- Problème : le locataire ne sait ni À QUI ni COMMENT payer (le bail ne portait
-- ni IBAN, ni titulaire). Les coordonnées du bailleur vivent dans
-- `User_Payment_Methods`, dont la RLS est VOLONTAIREMENT « propriétaire seul »
-- (`user_payment_methods_owner`, sans exception super admin). Cette décision ne
-- change pas : la table N'EST PAS ouverte. On expose un accès étroit, par RPC.
--
-- Règles d'accès (toutes obligatoires, sinon 0 ligne SANS erreur — aucun oracle
-- d'existence : « EDL inconnu », « pas ton EDL » et « EDL pas prêt » se
-- ressemblent) :
--   • auth.uid() non nul ;
--   • appelant = locataire_id de l'EDL, OU preneur (is_edl_preneur), OU le
--     propriétaire de l'EDL lui-même ;
--   • EDL actif, de type 'entree', FINALISÉ (le locataire va le signer) ;
--   • pour le LOCATAIRE/preneur seulement : bail pas terminé (bail_fin_effective
--     nul ou dans le futur) — un ancien locataire n'a plus de raison de relire
--     l'IBAN. Le propriétaire n'est pas concerné (il réimprime un bail résilié).
-- Un locataire non lié (ex. Sofia sur l'EDL de Lucas) n'obtient rien.
--
-- Contenu : celui du PROPRIÉTAIRE de l'EDL, et seulement ce qu'il a renseigné
-- (champ vide → null ; Wero/PayPal exposés seulement s'ils sont activés ET
-- renseignés). Si rien n'est renseigné : 0 ligne.
--
-- EXECUTE : révoqué de PUBLIC/anon, accordé à `authenticated`. Idempotent.
-- =============================================================================

create or replace function public.bailleur_payment_methods(p_edl_id bigint)
returns table (
  titulaire_compte text,
  iban             text,
  bic              text,
  telephone_wero   text,
  wero_actif       boolean,
  email_paypal     text,
  paypal_actif     boolean
)
language sql
stable
security definer
set search_path = public
as $$
  select
    nullif(btrim(pm.titulaire_compte), ''),
    nullif(btrim(pm.iban), ''),
    nullif(btrim(pm.bic), ''),
    case when pm.wero_actif   then nullif(btrim(pm.telephone_wero), '') end,
    (pm.wero_actif   and nullif(btrim(pm.telephone_wero), '') is not null),
    case when pm.paypal_actif then nullif(btrim(pm.email_paypal), '') end,
    (pm.paypal_actif and nullif(btrim(pm.email_paypal), '') is not null)
  from public.etat_de_lieux e
  join public."User_Payment_Methods" pm on pm.user_id = e.proprietaire_id
  where (select auth.uid()) is not null
    and e.id = p_edl_id
    and coalesce(e.actif, true)
    and e.type_edl = 'entree'
    and e.situation = 'finalise'
    and (
      e.proprietaire_id = (select auth.uid())
      or (
        (e.bail_fin_effective is null or e.bail_fin_effective >= current_date)
        and (e.locataire_id = (select auth.uid()) or public.is_edl_preneur(e.id))
      )
    )
    and (
      nullif(btrim(pm.titulaire_compte), '') is not null
      or nullif(btrim(pm.iban), '') is not null
      or nullif(btrim(pm.bic), '') is not null
      or (pm.wero_actif   and nullif(btrim(pm.telephone_wero), '') is not null)
      or (pm.paypal_actif and nullif(btrim(pm.email_paypal), '') is not null)
    );
$$;

revoke execute on function public.bailleur_payment_methods(bigint) from public, anon;
grant  execute on function public.bailleur_payment_methods(bigint) to authenticated;

comment on function public.bailleur_payment_methods(bigint) is
  'Coordonnées de paiement du bailleur d''un EDL d''entrée finalisé, pour son locataire/preneur (ou lui-même). 0 ligne sinon, sans erreur. Remplace une ouverture de User_Payment_Methods, qui reste propriétaire seul.';
