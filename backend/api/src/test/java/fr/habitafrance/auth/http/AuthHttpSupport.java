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
   * Cadastra COM confirmação: faz o /signup neutro, lê o link do e-mail (mock) e o resgata. Devolve
   * a resposta do /redeem (tem access_token, refresh_token e user, como a sessão do antigo signup).
   */
  Api.Resp cadastra(String email) throws Exception {
    Api.Resp s = api().signup(email, SENHA, java.util.Map.of("full_name", "Jean Test"));
    if (s.status() != 200) {
      return s;
    }
    registra(email);
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    return api().post("/auth/v1/redeem", java.util.Map.of("token", t[0], "kind", t[1]));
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
    Matcher mt = Pattern.compile("ott=([A-Za-z0-9_-]+)&k=([a-z]+)").matcher(m.text());
    if (!mt.find()) {
      throw new AssertionError("link sem ott no e-mail");
    }
    return new String[] {mt.group(1), mt.group(2)};
  }
}
