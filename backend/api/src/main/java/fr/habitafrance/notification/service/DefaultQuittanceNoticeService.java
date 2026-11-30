package fr.habitafrance.notification.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.ActivationStatus;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.notification.model.QuittanceDocument;
import fr.habitafrance.notification.model.RecetteContext;
import fr.habitafrance.notification.repository.RecetteMailRepository;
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
 * Só o dono da linha (ou super admin ativo); linha lida com os direitos do chamador (RLS);
 * destinatários SEMPRE derivados da linha; 1 envio por (linha, documento) a cada 24 h (reserva
 * atômica no banco, devolvida se o SMTP falhar); o e-mail nunca leva montante nem IBAN.
 */
@Service
public class DefaultQuittanceNoticeService implements QuittanceNoticeService {
  private final CallerResolver callers;
  private final RecetteMailRepository recettes;
  private final ProfilRepository profils;
  private final ActivationStatus activation;
  private final MailSender mail;
  private final QuittanceMailComposer composer;
  private final DevMailOverride dev;
  private final Throttle throttle;
  private final String appBase;
  private final RateRule perUser;

  public DefaultQuittanceNoticeService(
      CallerResolver callers,
      RecetteMailRepository recettes,
      ProfilRepository profils,
      ActivationStatus activation,
      @Qualifier("smtpMailSender") MailSender mail,
      QuittanceMailComposer composer,
      DevMailOverride dev,
      Throttle throttle,
      AppProperties app,
      RateLimitProperties limits) {
    this.callers = callers;
    this.recettes = recettes;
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
  public NotifyResult send(AuthenticatedPrincipal who, long recetteId, Optional<String> mailTo) {
    Appelant caller = callers.resolve(who);
    throttle.check("fn-send-quittance", caller.id().toString(), perUser);
    if (!recettes.isVisibleTo(caller.id(), recetteId)) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Accès refusé à cette ligne.");
    }
    RecetteContext r =
        recettes
            .context(recetteId)
            .orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND, "Ligne introuvable."));
    boolean owner = r.ownerId().equals(caller.id());
    boolean superAdmin = caller.type() == TypeCompte.SUPER_ADMIN && caller.isActive();
    if (!owner && !superAdmin) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Action réservée au bailleur.");
    }
    QuittanceDocument doc =
        QuittanceDocument.of(r)
            .orElseThrow(
                () ->
                    new ApiException(
                        ErrorCode.BAD_REQUEST,
                        "Cette ligne ne donne pas droit à un document.",
                        400));

    List<Profil> destinatarios = recipients(r);
    if (destinatarios.isEmpty()) {
      return NotifyResult.failed("aucun destinataire à notifier.");
    }
    Set<UserId> pending = activation.pending(destinatarios.stream().map(Profil::id).toList());
    // DEV: uma só entrega, na caixa de teste (e só se mailTo == DEV_TEST_EMAIL)
    Optional<Email> override = dev.honored(mailTo);
    List<Profil> alvos = override.isPresent() ? List.of(destinatarios.getFirst()) : destinatarios;

    if (!recettes.claim(recetteId, doc.code())) {
      return NotifyResult.skipped("déjà envoyé (24 h)");
    }
    String bien = joinBien(r);
    boolean any = false;
    Set<String> seen = new HashSet<>();
    for (Profil p : alvos) {
      Optional<Email> to = override.or(() -> MailBase.email(p.email()));
      if (to.isEmpty() || !seen.add(to.get().value())) {
        continue;
      }
      any |=
          mail.send(
              composer.compose(
                  to.get(),
                  doc,
                  r.dateEcheance(),
                  bien,
                  r.ownerFullName() == null ? "" : r.ownerFullName(),
                  MailBase.firstName(p.fullName()),
                  pending.contains(p.id()),
                  appBase));
    }
    if (!any) {
      recettes.release(recetteId, doc.code());
    }
    return NotifyResult.delivered(any);
  }

  private List<Profil> recipients(RecetteContext r) {
    return profils.findAll(r.tenantIds()).stream()
        .filter(p -> MailBase.email(p.email()).isPresent())
        .toList();
  }

  private static String joinBien(RecetteContext r) {
    String imm = r.immeubleName() == null ? "" : r.immeubleName();
    String ch = r.chambreName() == null ? "" : r.chambreName();
    return imm.isEmpty() ? ch : ch.isEmpty() ? imm : imm + " · " + ch;
  }
}
