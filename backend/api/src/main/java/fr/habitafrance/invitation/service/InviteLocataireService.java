package fr.habitafrance.invitation.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.invitation.model.CreateInvitation;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendInvitation;
import fr.habitafrance.invitation.model.TestMailReport;
import fr.habitafrance.invitation.model.TestMailRequest;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/** Rota {@code invite-locataire}: autorização do chamador + orquestração do convite. */
public interface InviteLocataireService {
  InviteResult create(AuthenticatedPrincipal who, CreateInvitation command);

  InviteResult resend(AuthenticatedPrincipal who, ResendInvitation command);

  /** Anula um convite pendente (apaga a conta ainda não ativada, sem contratos). */
  void delete(AuthenticatedPrincipal who, UserId target);

  /** Super admin: e-mail de diagnóstico, sem criar conta nem token. */
  TestMailReport sendTest(AuthenticatedPrincipal who, TestMailRequest command);
}
