package fr.habitafrance.shared.mail;

import java.util.concurrent.Executor;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Decorador: entrega ao SMTP em outra thread (virtual) e responde na hora. Assim o tempo de
 * /recover não depende do SMTP (não vira oráculo de "este e-mail existe").
 */
public class BackgroundMailSender implements MailSender {
  private static final Logger LOG = LoggerFactory.getLogger(BackgroundMailSender.class);
  private final MailSender delegate;
  private final Executor executor;

  public BackgroundMailSender(MailSender delegate, Executor executor) {
    this.delegate = delegate;
    this.executor = executor;
  }

  @Override
  public boolean send(MailMessage message) {
    executor.execute(
        () -> {
          try {
            delegate.send(message);
          } catch (RuntimeException e) {
            LOG.warn("falha no envio em segundo plano ({})", e.getClass().getSimpleName());
          }
        });
    return true;
  }
}
