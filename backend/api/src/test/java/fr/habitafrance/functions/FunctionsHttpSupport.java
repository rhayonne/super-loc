package fr.habitafrance.functions;

import fr.habitafrance.auth.service.AccessTokenIssuer;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.support.Api;
import fr.habitafrance.support.World;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

/** Base dos ITs das rotas /functions/v1: cenário real no sandbox + e-mails capturados (mock). */
abstract class FunctionsHttpSupport {
  @MockitoBean(name = "smtpMailSender")
  MailSender smtp;

  @MockitoBean(name = "backgroundMailSender")
  MailSender bg;

  @Autowired MockMvc mvc;
  @Autowired AccessTokenIssuer issuer;
  @Autowired RateLimiter limiter;
  World world;
  Api api;

  @BeforeEach
  void abre() {
    world = new World(issuer);
    api = new Api(mvc);
    limiter.reset();
    org.mockito.Mockito.when(smtp.send(org.mockito.ArgumentMatchers.any())).thenReturn(true);
  }

  @AfterEach
  void fecha() {
    world.close();
  }

  Api.Resp fn(String name, Object body, String token) throws Exception {
    return api.post("/functions/v1/" + name, body, token);
  }
}
