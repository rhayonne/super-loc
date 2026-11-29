package fr.habitafrance.shared.web;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;

class ClientIpResolverTest {

  private MockHttpServletRequest req(String remote, String xff) {
    MockHttpServletRequest r = new MockHttpServletRequest();
    r.setRemoteAddr(remote);
    if (xff != null) {
      r.addHeader("X-Forwarded-For", xff);
    }
    return r;
  }

  @Test
  void sem_proxy_confiavel_ignora_x_forwarded_for_spoofado() {
    assertThat(new ClientIpResolver(false).resolve(req("10.0.0.5", "6.6.6.6")))
        .isEqualTo("10.0.0.5");
  }

  @Test
  void com_proxy_confiavel_usa_o_ultimo_da_cadeia_que_o_proxy_acrescentou() {
    assertThat(new ClientIpResolver(true).resolve(req("172.18.0.2", "6.6.6.6, 203.0.113.9")))
        .isEqualTo("203.0.113.9");
  }

  @Test
  void com_proxy_mas_sem_cabecalho_ou_invalido_cai_no_remote_addr() {
    assertThat(new ClientIpResolver(true).resolve(req("172.18.0.2", null))).isEqualTo("172.18.0.2");
    assertThat(new ClientIpResolver(true).resolve(req("172.18.0.2", "nao-e-ip; drop table")))
        .isEqualTo("172.18.0.2");
  }

  @Test
  void ipv6_valido_e_aceito() {
    assertThat(new ClientIpResolver(true).resolve(req("::1", "2001:db8::1")))
        .isEqualTo("2001:db8::1");
  }
}
