package fr.habitafrance.shared.config;

import java.util.List;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Configuração geral (vinda do .env): URL do app, CORS, override de e-mail de dev, proxy confiável.
 */
@ConfigurationProperties("api")
public record AppProperties(
    @DefaultValue("http://localhost:44785") String appUrl,
    @DefaultValue List<String> allowedOrigins,
    String devTestEmail,
    @DefaultValue("false") boolean trustProxy,
    @DefaultValue Mail mail) {

  public record Mail(@DefaultValue("HabitaFrance <no-reply@habitafrance.local>") String from) {}

  public AppProperties {
    allowedOrigins = allowedOrigins == null ? List.of() : List.copyOf(allowedOrigins);
    if (mail == null) {
      mail = new Mail("HabitaFrance <no-reply@habitafrance.local>");
    }
  }
}
