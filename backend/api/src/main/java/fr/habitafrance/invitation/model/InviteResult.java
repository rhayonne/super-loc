package fr.habitafrance.invitation.model;

import fr.habitafrance.auth.model.UserId;

/** O link NUNCA volta aqui: quem o tem ativa a conta; só sai por e-mail. */
public record InviteResult(UserId userId, boolean emailSent) {}
