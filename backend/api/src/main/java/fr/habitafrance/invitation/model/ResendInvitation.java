package fr.habitafrance.invitation.model;

import fr.habitafrance.auth.model.UserId;
import java.util.Optional;

/** « resend »: o endereço de destino NUNCA vem do corpo, é o e-mail real da conta. */
public record ResendInvitation(
    UserId target,
    Optional<String> immeubleNom,
    Optional<String> chambreNom,
    Optional<String> dateEntree,
    Optional<String> mailTo,
    Optional<String> redirectTo) {}
