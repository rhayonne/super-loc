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
  @Autowired fr.habitafrance.auth.service.LoginDelay loginDelay;

  @Autowired
  @org.springframework.beans.factory.annotation.Qualifier("backgroundMailSender")
  MailSender backgroundMock;

  final List<UserId> criados = new ArrayList<>();

  @org.junit.jupiter.api.BeforeEach
  void zeraAtrasoDeLogin() {
    loginDelay.reset();
  }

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

  /**
   * Cadastra pelo fluxo REAL de 3 passos (E4c): /signup só com o e-mail, link do e-mail (mock) em
   * /redeem (sessão LIMITADA) e /password/set com a senha {@link #SENHA}. Devolve a resposta do
   * /password/set: a sessão normal (access_token, refresh_token, user).
   */
  Api.Resp cadastra(String email) throws Exception {
    return cadastra(email, java.util.Map.of("full_name", "Jean Test"));
  }

  Api.Resp cadastra(String email, java.util.Map<String, Object> data) throws Exception {
    Api.Resp s = api().signupEmailOnly(email, data);
    if (s.status() != 200) {
      return s;
    }
    registra(email);
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    Api.Resp red = api().post("/auth/v1/redeem", java.util.Map.of("token", t[0], "kind", t[1]));
    if (red.status() != 200) {
      return red;
    }
    return api().setPassword(red.body().path("access_token").asString(), SENHA);
  }

  /** Marca o usuário (já criado por um /signup direto) para limpeza. */
  void registra(String email) {
    users
        .findForLogin(fr.habitafrance.shared.model.Email.of(email))
        .ifPresent(u -> criados.add(u.id()));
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
    Matcher mt = Pattern.compile("ott=([A-Za-z0-9_-]+)&k=([a-z_]+)").matcher(m.text());
    if (!mt.find()) {
      throw new AssertionError("link sem ott no e-mail");
    }
    return new String[] {mt.group(1), mt.group(2)};
  }
}
