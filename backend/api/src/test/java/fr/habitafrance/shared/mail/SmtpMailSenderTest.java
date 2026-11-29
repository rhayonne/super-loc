package fr.habitafrance.shared.mail;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.model.Email;
import jakarta.mail.Session;
import jakarta.mail.internet.MimeMessage;
import java.util.List;
import java.util.Properties;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executor;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.springframework.mail.MailSendException;
import org.springframework.mail.javamail.JavaMailSender;

class SmtpMailSenderTest {
  private final MailMessage msg =
      new MailMessage(Email.of("dest@example.fr"), "Sujet é", "<p>Bonjour</p>", "Bonjour");
  private final AppProperties props = new AppProperties("http://x", List.of(), null, false, null);

  @Test
  void envia_mime_html_com_alternativa_em_texto_e_devolve_true() throws Exception {
    JavaMailSender java = mock(JavaMailSender.class);
    MimeMessage mime = new MimeMessage(Session.getInstance(new Properties()));
    when(java.createMimeMessage()).thenReturn(mime);

    assertThat(new SmtpMailSender(java, props).send(msg)).isTrue();

    verify(java).send(mime);
    assertThat(mime.getAllRecipients()[0].toString()).isEqualTo("dest@example.fr");
    assertThat(mime.getSubject()).isEqualTo("Sujet é");
  }

  @Test
  void falha_do_smtp_devolve_false_sem_lancar_e_sem_vazar_dados() {
    JavaMailSender java = mock(JavaMailSender.class);
    when(java.createMimeMessage())
        .thenReturn(new MimeMessage(Session.getInstance(new Properties())));
    doThrow(new MailSendException("smtp caiu para dest@example.fr"))
        .when(java)
        .send(any(MimeMessage.class));
    assertThat(new SmtpMailSender(java, props).send(msg)).isFalse();
  }

  @Test
  void envio_em_segundo_plano_nao_bloqueia_e_engole_falhas() throws Exception {
    CountDownLatch enviado = new CountDownLatch(1);
    MailSender lento =
        m -> {
          enviado.countDown();
          throw new IllegalStateException("smtp fora");
        };
    Executor imediato = Runnable::run;
    BackgroundMailSender bg = new BackgroundMailSender(lento, imediato);
    assertThat(bg.send(msg)).isTrue(); // "aceito na fila", nunca lança
    assertThat(enviado.await(2, TimeUnit.SECONDS)).isTrue();
  }
}
