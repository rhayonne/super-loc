package fr.habitafrance.shared.mail;

import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.model.InvalidEmailException;
import java.util.Optional;

/**
 * Override de destinatário de DEV ({@code mailTo}). Só vale se for IGUAL a {@code DEV_TEST_EMAIL}
 * do servidor: senão um chamador desviaria o e-mail (link de ativação etc.) para um endereço dele.
 * Em produção a variável fica vazia e o override nunca é honrado.
 */
public class DevMailOverride {
  private final String devTestEmail;

  public DevMailOverride(AppProperties props) {
    this.devTestEmail = props.devTestEmail() == null ? "" : props.devTestEmail().strip();
  }

  /** O endereço de teste, se {@code mailTo} for exatamente ele. */
  public Optional<Email> honored(Optional<String> mailTo) {
    return mailTo
        .map(String::strip)
        .filter(m -> !devTestEmail.isEmpty() && m.equalsIgnoreCase(devTestEmail))
        .flatMap(DevMailOverride::parse);
  }

  /** O destinatário efetivo: o de teste (se honrado) ou o real. */
  public Email resolve(Email real, Optional<String> mailTo) {
    return honored(mailTo).orElse(real);
  }

  private static Optional<Email> parse(String raw) {
    try {
      return Optional.of(Email.of(raw));
    } catch (InvalidEmailException e) {
      return Optional.empty();
    }
  }
}
