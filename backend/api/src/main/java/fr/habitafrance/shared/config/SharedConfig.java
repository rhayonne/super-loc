package fr.habitafrance.shared.config;

import fr.habitafrance.shared.mail.BackgroundMailSender;
import fr.habitafrance.shared.mail.DevMailOverride;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.mail.SmtpMailSender;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.shared.web.ClientIpResolver;
import java.time.Clock;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.mail.javamail.JavaMailSender;

/** Beans transversais (relógio, limitador, IP do cliente, e-mail). */
@Configuration
public class SharedConfig {

  @Bean
  Clock clock() {
    return Clock.systemUTC();
  }

  @Bean
  RateLimiter rateLimiter(Clock clock, RateLimitProperties props) {
    return new InMemoryRateLimiter(clock, props.maxTrackedKeys());
  }

  @Bean
  ClientIpResolver clientIpResolver(AppProperties props) {
    return new ClientIpResolver(props.trustProxy());
  }

  @Bean
  LinkFactory linkFactory(AppProperties props) {
    return new LinkFactory(props);
  }

  @Bean
  DevMailOverride devMailOverride(AppProperties props) {
    return new DevMailOverride(props);
  }

  /** Envio síncrono (convites: precisam saber se o SMTP aceitou). */
  @Bean("smtpMailSender")
  MailSender smtpMailSender(JavaMailSender java, AppProperties props) {
    return new SmtpMailSender(java, props);
  }

  /** Trabalho de segundo plano em threads virtuais (e-mails, link de desbloqueio). */
  @Bean("backgroundExecutor")
  Executor backgroundExecutor() {
    return Executors.newVirtualThreadPerTaskExecutor();
  }

  /** Envio em thread virtual (recovery: o tempo de resposta não depende do SMTP). */
  @Bean("backgroundMailSender")
  MailSender backgroundMailSender(
      @Qualifier("smtpMailSender") MailSender smtp,
      @Qualifier("backgroundExecutor") Executor executor) {
    return new BackgroundMailSender(smtp, executor);
  }
}
