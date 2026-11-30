package fr.habitafrance.invitation.service;

import fr.habitafrance.invitation.model.InviteCommand;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendCommand;

/**
 * Convite de locataire: cria a conta, emite o link de uso único e o envia por e-mail. A AUTORIZAÇÃO
 * de quem pode convidar/reenviar é decidida antes (ver {@link InviteLocataireService}).
 */
public interface InvitationService {
  InviteResult invite(InviteCommand command);

  /** « Renvoyer » para conta ainda pendente: novo link (o anterior deixa de valer). */
  InviteResult resend(ResendCommand command);

  /** Conta já ativada: link de redefinição de senha (e-mail de redefinição). */
  InviteResult reset(ResendCommand command);
}
