package fr.habitafrance.invitation.service;

import fr.habitafrance.invitation.model.InviteCommand;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendCommand;

/** Convite de locataire (substitui o modo create/resend da edge function invite-locataire). */
public interface InvitationService {
  InviteResult invite(InviteCommand command);

  InviteResult resend(ResendCommand command);
}
