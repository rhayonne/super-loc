package fr.habitafrance.notification.service;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.atLeast;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.ActivationStatus;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.mail.DevMailOverride;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import fr.habitafrance.shared.ratelimit.Throttle;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.time.Clock;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.mockito.ArgumentCaptor;

/** Peças comuns dos testes unitários dos serviços de notificação (e-mail capturado, sem SMTP). */
final class NoticeSupport {
  static final String DEV = "boite-test@dev.fr";
  final AuthenticatedPrincipal who =
      new AuthenticatedPrincipal(UUID.randomUUID(), UUID.randomUUID());
  final CallerResolver callers = mock(CallerResolver.class);
  final MailSender mail = mock(MailSender.class);
  final ActivationStatus activation = mock(ActivationStatus.class);
  final Throttle throttle = new Throttle(new InMemoryRateLimiter(Clock.systemUTC(), 1000));
  final AppProperties app =
      new AppProperties("https://app.habitafrance.fr/", List.of(), DEV, false, null);
  final DevMailOverride dev = new DevMailOverride(app);
  final RateLimitProperties limits = new RateLimitProperties(30, 150, 30, 1000, 30, 10);

  NoticeSupport(Appelant caller) {
    when(callers.resolve(who)).thenReturn(caller);
    when(mail.send(any())).thenReturn(true);
    when(activation.pending(any())).thenReturn(Set.of());
  }

  void pending(UserId... ids) {
    when(activation.pending(any())).thenReturn(Set.of(ids));
  }

  List<MailMessage> sent() {
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail, atLeast(0)).send(cap.capture());
    return new ArrayList<>(cap.getAllValues());
  }
}
