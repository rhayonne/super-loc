package fr.habitafrance.auth.http;

import static org.mockito.Mockito.atLeastOnce;
import static org.mockito.Mockito.verify;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.support.Api;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.AfterEach;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.test.web.servlet.MockMvc;

/** Base dos testes HTTP: cliente, limpeza de usuários criados e captura de e-mails. */
abstract class AuthHttpSupport {
  static final String SENHA = "Sup3rSecret!xyz";
  @Autowired MockMvc mvc;
  @Autowired UserRepository users;
  final List<UserId> criados = new ArrayList<>();
  Api api;

  Api api() {
    if (api == null) {
      api = new Api(mvc);
    }
    return api;
  }

  @AfterEach
  void limpaUsuarios() {
    criados.forEach(users::delete);
    criados.clear();
  }

  static String email() {
    return "http-" + UUID.randomUUID() + "@example.fr";
  }

  /** Cadastra e registra para limpeza. */
  Api.Resp cadastra(String email) throws Exception {
    Api.Resp r = api().signup(email, SENHA, java.util.Map.of("full_name", "Jean Test"));
    if (r.status() == 200) {
      criados.add(UserId.of(r.body().path("user").path("id").asString()));
    }
    return r;
  }

  /** Último e-mail enviado ao destinatário (do mock do envio em segundo plano). */
  static MailMessage ultimoEmail(MailSender mock, String para) {
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mock, atLeastOnce()).send(cap.capture());
    List<MailMessage> todos = cap.getAllValues();
    for (int i = todos.size() - 1; i >= 0; i--) {
      if (todos.get(i).to().value().equals(para)) {
        return todos.get(i);
      }
    }
    throw new AssertionError("nenhum e-mail para o destinatário");
  }

  static String[] ottDoTexto(MailMessage m) {
    Matcher mt = Pattern.compile("ott=([A-Za-z0-9_-]+)&k=([a-z]+)").matcher(m.text());
    if (!mt.find()) {
      throw new AssertionError("link sem ott no e-mail");
    }
    return new String[] {mt.group(1), mt.group(2)};
  }
}
