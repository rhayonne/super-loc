package fr.habitafrance.invitation.model;

import fr.habitafrance.auth.model.UserId;
import java.util.Optional;

/** « create » do invite-locataire (dados do corpo; nada aqui é confiável como autorização). */
public record CreateInvitation(
    String fullName,
    String email,
    Optional<String> phone,
    Optional<String> dateOfBirth,
    Optional<UserId> onBehalfOf,
    Optional<String> immeubleNom,
    Optional<String> chambreNom,
    Optional<String> dateEntree,
    Optional<String> mailTo,
    Optional<String> redirectTo) {}
