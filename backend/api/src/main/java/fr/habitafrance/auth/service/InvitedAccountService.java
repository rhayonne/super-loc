package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.InvitedAccount;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.shared.model.Email;
import java.util.Optional;

/**
 * Provisiona contas convidadas (operação interna; a rota HTTP pública é da etapa E4, com
 * autorização do bailleur).
 */
public interface InvitedAccountService {
  /** Cria a conta (needs_completion, senha aleatória jamais enviada) + token de convite. */
  default InvitedAccount create(
      Email email,
      Optional<String> fullName,
      String invitedByName,
      String invitedByRole,
      UserId createdBy) {
    return create(
        email,
        fullName,
        Optional.empty(),
        Optional.empty(),
        invitedByName,
        invitedByRole,
        createdBy);
  }

  /** Idem, com telefone e data de nascimento (opcionais; o banco aplica a lista branca). */
  InvitedAccount create(
      Email email,
      Optional<String> fullName,
      Optional<String> phone,
      Optional<String> dateOfBirth,
      String invitedByName,
      String invitedByRole,
      UserId createdBy);

  /**
   * Link de redefinição (token {@code recovery}) para uma conta JÁ ativada, pedido por quem tem
   * autoridade sobre ela. O link anterior do mesmo tipo deixa de valer.
   */
  InvitedAccount issueReset(UserId id, UserId createdBy);

  /** "Renvoyer": novo token (o anterior deixa de valer). Só para conta ainda não ativada. */
  InvitedAccount reissue(UserId id, UserId createdBy);
}
