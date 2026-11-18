-- A RPC ne doit être appelable que par des utilisateurs connectés.
revoke execute on function public.notify_edl_proprietaire(bigint, text, text, text) from anon;
