package fr.habitafrance.invitation.service;

import fr.habitafrance.auth.model.InvitedAccount;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.service.InvitedAccountService;
import fr.habitafrance.invitation.model.InviteCommand;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendCommand;
import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.model.InvalidEmailException;
import java.util.Optional;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/**
 * Convite: cria a conta e envia o e-mail com o link de uso único. {@code mailTo} (override de dev)
 * só é honrado se for IGUAL a {@code DEV_TEST_EMAIL} do servidor: senão um chamador desviaria o
 * link de ativação (quem o abre ativa a conta) para um endereço dele.
 */
@Service
public class DefaultInvitationService implements InvitationService {
  private final InvitedAccountService accounts;
  private final MailSender mail;
  private final LinkFactory links;
  private final InvitationMailComposer composer;
  private final String devTestEmail;

  public DefaultInvitationService(
      InvitedAccountService accounts,
      @Qualifier("smtpMailSender") MailSender mail,
      LinkFactory links,
      InvitationMailComposer composer,
      AppProperties app) {
    this.accounts = accounts;
    this.mail = mail;
    this.links = links;
    this.composer = composer;
    this.devTestEmail = app.devTestEmail() == null ? "" : app.devTestEmail().strip();
  }

  @Override
  public InviteResult invite(InviteCommand c) {
    Email email;
    try {
      email = Email.of(c.email());
    } catch (InvalidEmailException e) {
      throw new ApiException(ErrorCode.EMAIL_ADDRESS_INVALID);
    }
    InvitedAccount account =
        accounts.create(email, c.fullName(), c.invitedByName(), c.invitedByRole(), c.invitedBy());
    boolean sent =
        send(
            account,
            c.invitedByName(),
            c.immeubleNom(),
            c.chambreNom(),
            c.dateEntree(),
            c.mailTo(),
            c.redirectTo());
    return new InviteResult(account.id(), sent);
  }

  @Override
  public InviteResult resend(ResendCommand c) {
    InvitedAccount account = accounts.reissue(c.target(), c.invitedBy());
    boolean sent =
        send(
            account,
            c.invitedByName(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            c.mailTo(),
            c.redirectTo());
    return new InviteResult(account.id(), sent);
  }

  private boolean send(
      InvitedAccount a,
      String bailleur,
      Optional<String> immeuble,
      Optional<String> chambre,
      Optional<String> dateEntree,
      Optional<String> mailTo,
      Optional<String> redirectTo) {
    String link = links.build(redirectTo, a.token().value(), TokenKind.INVITE.code());
    Email destino = destinatario(a.email(), mailTo);
    return mail.send(
        composer.compose(
            destino, a.fullName(), bailleur, immeuble, chambre, dateEntree, link, a.ttlSeconds()));
  }

  private Email destinatario(Email real, Optional<String> mailTo) {
    return mailTo
        .filter(m -> !devTestEmail.isEmpty() && m.strip().equalsIgnoreCase(devTestEmail))
        .map(Email::of)
        .orElse(real);
  }
}
