package fr.habitafrance.invitation.model;

import fr.habitafrance.auth.model.UserId;
import java.util.Optional;

/**
 * Pedido de convite (já autorizado pelo chamador: bailleur ou admin). {@code dateEntree} em ISO
 * (AAAA-MM-JJ). {@code invitedByName/Role} vão para a metadata de exibição da conta (quem criou o
 * perfil); {@code bailleurNom} é o nome mostrado no e-mail (o bailleur a quem a conta é ligada).
 */
public record InviteCommand(
    String email,
    Optional<String> fullName,
    Optional<String> phone,
    Optional<String> dateOfBirth,
    String invitedByName,
    String invitedByRole,
    UserId invitedBy,
    String bailleurNom,
    Optional<String> immeubleNom,
    Optional<String> chambreNom,
    Optional<String> dateEntree,
    Optional<String> mailTo,
    Optional<String> redirectTo) {

  /** Forma curta (sem telefone/nascimento; o bailleur do e-mail é quem convida). */
  public InviteCommand(
      String email,
      Optional<String> fullName,
      String invitedByName,
      String invitedByRole,
      UserId invitedBy,
      Optional<String> immeubleNom,
      Optional<String> chambreNom,
      Optional<String> dateEntree,
      Optional<String> mailTo,
      Optional<String> redirectTo) {
    this(
        email,
        fullName,
        Optional.empty(),
        Optional.empty(),
        invitedByName,
        invitedByRole,
        invitedBy,
        invitedByName,
        immeubleNom,
        chambreNom,
        dateEntree,
        mailTo,
        redirectTo);
  }
}
