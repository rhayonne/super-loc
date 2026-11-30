package fr.habitafrance.invitation.model;

import fr.habitafrance.auth.model.UserId;
import java.util.Optional;

/** Reenvio do convite (conta pendente) ou link de redefinição (conta já ativada). */
public record ResendCommand(
    UserId target,
    UserId invitedBy,
    String invitedByName,
    Optional<String> immeubleNom,
    Optional<String> chambreNom,
    Optional<String> dateEntree,
    Optional<String> mailTo,
    Optional<String> redirectTo) {

  public ResendCommand(
      UserId target,
      UserId invitedBy,
      String invitedByName,
      Optional<String> mailTo,
      Optional<String> redirectTo) {
    this(
        target,
        invitedBy,
        invitedByName,
        Optional.empty(),
        Optional.empty(),
        Optional.empty(),
        mailTo,
        redirectTo);
  }
}
