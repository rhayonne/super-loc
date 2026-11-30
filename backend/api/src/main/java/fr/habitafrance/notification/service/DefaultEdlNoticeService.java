package fr.habitafrance.notification.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.ActivationStatus;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.edl.model.EdlContext;
import fr.habitafrance.edl.service.EdlAccess;
import fr.habitafrance.notification.model.EdlEvent;
import fr.habitafrance.notification.model.EdlNotice;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.DevMailOverride;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.ratelimit.RateRule;
import fr.habitafrance.shared.ratelimit.Throttle;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.time.Duration;
import java.util.HashSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/**
 * O EDL é lido pela RLS do chamador ({@link EdlAccess#visibleContext}): sem direito, 403. Os
 * eventos accepte/addition exigem ainda que o chamador seja locatário/preneur do EDL (mesmo 403).
 * Um envio por destinatário (nunca um {@code To:} com todos os colocatários). Conta não ativada: o
 * aviso sai SEM link (gerar outro link de ativação invalidaria o do convite).
 */
@Service
public class DefaultEdlNoticeService implements EdlNoticeService {
  private final CallerResolver callers;
  private final EdlAccess edls;
  private final ProfilRepository profils;
  private final ActivationStatus activation;
  private final MailSender mail;
  private final EdlMailComposer composer;
  private final DevMailOverride dev;
  private final Throttle throttle;
  private final String appBase;
  private final RateRule perUser;

  public DefaultEdlNoticeService(
      CallerResolver callers,
      EdlAccess edls,
      ProfilRepository profils,
      ActivationStatus activation,
      @Qualifier("smtpMailSender") MailSender mail,
      EdlMailComposer composer,
      DevMailOverride dev,
      Throttle throttle,
      AppProperties app,
      RateLimitProperties limits) {
    this.callers = callers;
    this.edls = edls;
    this.profils = profils;
    this.activation = activation;
    this.mail = mail;
    this.composer = composer;
    this.dev = dev;
    this.throttle = throttle;
    this.appBase = MailBase.appBase(app.appUrl());
    this.perUser = new RateRule(limits.functionsPerMinute(), Duration.ofMinutes(1));
  }

  @Override
  public NotifyResult notifyEdl(AuthenticatedPrincipal who, EdlNotice n) {
    Appelant caller = callers.resolve(who);
    throttle.check("fn-notify-edl", caller.id().toString(), perUser);
    EdlContext edl = edls.visibleContext(caller.id(), n.edlId());
    if (n.event().isBailOrSignRequest()) {
      return toParty(caller, edl, n);
    }
    // accepte / addition: ato DO locatário (ou preneur) deste EDL. Quem apenas VÊ o EDL (bailleur,
    // admin,
    // membro da entreprise, outro locatário com leitura) recebe a MESMA recusa de « a RLS não o
    // mostra ».
    if (!edl.tenantIds().contains(caller.id())) {
      throw new ApiException(ErrorCode.FORBIDDEN, EdlAccess.DENIED_MESSAGE);
    }
    return toOwner(caller, edl, n);
  }

  private NotifyResult toOwner(Appelant caller, EdlContext edl, EdlNotice n) {
    Optional<Email> to = dev.honored(n.mailTo()).or(() -> MailBase.email(edl.ownerEmail()));
    if (to.isEmpty()) {
      throw new ApiException(ErrorCode.NOT_FOUND, "e-mail propriétaire introuvable.");
    }
    // o nome vem do perfil do chamador; o enviado pelo cliente só serve se o perfil não tem nome
    String who =
        caller.fullName().isBlank()
            ? n.locataireNom().filter(s -> !s.isBlank()).orElse("Le locataire")
            : caller.fullName();
    return NotifyResult.delivered(
        mail.send(composer.toOwner(to.get(), n.event(), edl, who, n.comodo(), n.texte())));
  }

  private NotifyResult toParty(Appelant caller, EdlContext edl, EdlNotice n) {
    boolean callerIsTenant = edl.tenantIds().contains(caller.id());
    if (n.event() == EdlEvent.A_SIGNER && callerIsTenant) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Action réservée au bailleur.");
    }
    boolean toTenants = !callerIsTenant;
    Optional<NotifyResult> skip = skipReason(n.event(), edl, toTenants);
    if (skip.isPresent()) {
      return skip.get();
    }
    List<Recipient> recipients = recipients(edl, toTenants);
    if (recipients.isEmpty()) {
      return NotifyResult.failed("aucun destinataire à notifier.");
    }
    Optional<Email> override = dev.honored(n.mailTo());
    if (override.isPresent()) {
      Recipient first = recipients.getFirst();
      recipients = List.of(new Recipient(override.get(), first.fullName(), first.pending()));
    }
    String bailleur = edl.ownerFullName();
    String otherParty = toTenants ? bailleur : caller.fullName();
    Set<String> seen = new HashSet<>();
    boolean any = false;
    for (Recipient r : recipients) {
      if (!seen.add(r.to().value())) {
        continue;
      }
      any |=
          mail.send(
              composer.toParty(
                  r.to(),
                  n.event(),
                  edl,
                  MailBase.firstName(r.fullName()),
                  r.pending(),
                  bailleur,
                  otherParty,
                  toTenants,
                  appBase));
    }
    return NotifyResult.delivered(any);
  }

  private static Optional<NotifyResult> skipReason(
      EdlEvent event, EdlContext edl, boolean toTenants) {
    boolean sigP = edl.bailSignedByProprietaire();
    boolean sigL = edl.bailSignedByLocataire();
    if (event == EdlEvent.BAIL_A_SIGNER) {
      boolean callerSigned = toTenants ? sigP : sigL;
      boolean recipientSigned = toTenants ? sigL : sigP;
      if (!callerSigned) {
        return Optional.of(NotifyResult.skipped("appelant non signataire"));
      }
      if (recipientSigned) {
        return Optional.of(NotifyResult.skipped("déjà signé"));
      }
    } else if (event == EdlEvent.BAIL_SIGNE && !(sigP && sigL)) {
      // sem regra « último a assinar »: *_signed_at vem do relógio do cliente
      return Optional.of(NotifyResult.skipped("bail non signé des deux parties"));
    }
    return Optional.empty();
  }

  private record Recipient(Email to, String fullName, boolean pending) {}

  private List<Recipient> recipients(EdlContext edl, boolean toTenants) {
    if (!toTenants) {
      return MailBase.email(edl.ownerEmail())
          .map(e -> List.of(new Recipient(e, edl.ownerFullName(), false)))
          .orElse(List.of());
    }
    Set<UserId> pending = activation.pending(edl.tenantIds());
    return profils.findAll(edl.tenantIds()).stream()
        .flatMap(p -> MailBase.email(p.email()).map(e -> toRecipient(e, p, pending)).stream())
        .toList();
  }

  private static Recipient toRecipient(Email e, Profil p, Set<UserId> pending) {
    return new Recipient(e, p.fullName(), pending.contains(p.id()));
  }
}
