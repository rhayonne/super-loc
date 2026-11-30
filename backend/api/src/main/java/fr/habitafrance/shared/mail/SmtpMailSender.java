package fr.habitafrance.shared.mail;

import fr.habitafrance.shared.config.AppProperties;
import jakarta.mail.internet.MimeMessage;
import java.nio.charset.StandardCharsets;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.mail.javamail.MimeMessageHelper;

/** Envio síncrono por SMTP (Mailpit em dev). O log nunca traz destinatário nem conteúdo. */
public class SmtpMailSender implements MailSender {
  private static final Logger LOG = LoggerFactory.getLogger(SmtpMailSender.class);
  private final JavaMailSender java;
  private final String from;

  public SmtpMailSender(JavaMailSender java, AppProperties props) {
    this.java = java;
    this.from = props.mail().from();
  }

  @Override
  public boolean isConfigured() {
    return !(java instanceof org.springframework.mail.javamail.JavaMailSenderImpl impl)
        || (impl.getHost() != null && !impl.getHost().isBlank());
  }

  @Override
  public boolean send(MailMessage message) {
    try {
      MimeMessage mime = java.createMimeMessage();
      MimeMessageHelper helper = new MimeMessageHelper(mime, true, StandardCharsets.UTF_8.name());
      helper.setFrom(from);
      helper.setTo(message.to().value());
      helper.setSubject(message.subject());
      helper.setText(message.text(), message.html());
      java.send(mime);
      return true;
    } catch (Exception e) {
      LOG.warn("falha ao enviar e-mail ({})", e.getClass().getSimpleName());
      return false;
    }
  }
}
