package fr.habitafrance.invitation.repository;

import fr.habitafrance.auth.model.UserId;

/** Marcas do convite em {@code Users_Client}, só por funções {@code app_fn.*}. */
public interface InvitationRepository {
  /** Liga a conta ao bailleur que a convidou (RLS e « Locataires invités » dependem disto). */
  void setInviter(UserId invitee, UserId inviter);

  void markSent(UserId invitee);
}
