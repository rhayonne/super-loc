package fr.habitafrance.invitation.model;

import fr.habitafrance.auth.model.UserId;
import java.util.Optional;

/**
 * Pedido de convite (já autorizado pelo chamador: bailleur ou admin). {@code dateEntree} em ISO
 * (AAAA-MM-JJ).
 */
public record InviteCommand(
    String email,
    Optional<String> fullName,
    String invitedByName,
    String invitedByRole,
    UserId invitedBy,
    Optional<String> immeubleNom,
    Optional<String> chambreNom,
    Optional<String> dateEntree,
    Optional<String> mailTo,
    Optional<String> redirectTo) {}
