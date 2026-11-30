package fr.habitafrance.invitation.service;

import fr.habitafrance.auth.model.InvitedAccount;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.service.InvitedAccountService;
import fr.habitafrance.invitation.model.InvitationKind;
import fr.habitafrance.invitation.model.InviteCommand;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendCommand;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.DevMailOverride;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.model.InvalidEmailException;
import java.util.Optional;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/**
 * Convite: cria a conta e envia o e-mail com o link de uso único. {@code mailTo} (override de dev)
 * só é honrado se for IGUAL a {@code DEV_TEST_EMAIL} do servidor ({@link DevMailOverride}): senão
 * um chamador desviaria o link de ativação (quem o abre ativa a conta) para um endereço dele.
 */
@Service
public class DefaultInvitationService implements InvitationService {
  private final InvitedAccountService accounts;
  private final MailSender mail;
  private final LinkFactory links;
  private final InvitationMailComposer composer;
  private final DevMailOverride dev;

  public DefaultInvitationService(
      InvitedAccountService accounts,
      @Qualifier("smtpMailSender") MailSender mail,
      LinkFactory links,
      InvitationMailComposer composer,
      DevMailOverride dev) {
    this.accounts = accounts;
    this.mail = mail;
    this.links = links;
    this.composer = composer;
    this.dev = dev;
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
        accounts.create(
            email,
            c.fullName(),
            c.phone(),
            c.dateOfBirth(),
            c.invitedByName(),
            c.invitedByRole(),
            c.invitedBy());
    boolean sent =
        send(
            InvitationKind.INVITE,
            account,
            c.bailleurNom(),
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
    return new InviteResult(
        account.id(), send(InvitationKind.REMINDER, account, c.invitedByName(), c));
  }

  @Override
  public InviteResult reset(ResendCommand c) {
    InvitedAccount account = accounts.issueReset(c.target(), c.invitedBy());
    return new InviteResult(
        account.id(), send(InvitationKind.RESET, account, c.invitedByName(), c));
  }

  private boolean send(InvitationKind kind, InvitedAccount a, String bailleur, ResendCommand c) {
    return send(
        kind,
        a,
        bailleur,
        c.immeubleNom(),
        c.chambreNom(),
        c.dateEntree(),
        c.mailTo(),
        c.redirectTo());
  }

  private boolean send(
      InvitationKind kind,
      InvitedAccount a,
      String bailleur,
      Optional<String> immeuble,
      Optional<String> chambre,
      Optional<String> dateEntree,
      Optional<String> mailTo,
      Optional<String> redirectTo) {
    TokenKind token = kind == InvitationKind.RESET ? TokenKind.RECOVERY : TokenKind.INVITE;
    String link = links.build(redirectTo, a.token().value(), token.code());
    Email destino = dev.resolve(a.email(), mailTo);
    MailMessage message =
        composer.compose(
            kind,
            destino,
            a.fullName(),
            bailleur,
            immeuble,
            chambre,
            dateEntree,
            link,
            a.ttlSeconds());
    return mail.send(message);
  }
}
