package fr.habitafrance.shared.web;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;

class FunctionsPathTest {
  private static boolean m(String uri) {
    MockHttpServletRequest r = new MockHttpServletRequest("POST", uri);
    r.setRequestURI(uri);
    return FunctionsPath.matches(r);
  }

  @Test
  void functions_e_storage_usam_o_erro_json_com_a_chave_error() {
    assertThat(m("/functions/v1/notify-edl")).isTrue();
    assertThat(m("/storage/v1/object/upload-url")).isTrue();
  }

  @Test
  void auth_e_outras_rotas_continuam_com_problem_json() {
    assertThat(m("/auth/v1/token")).isFalse();
    assertThat(m("/storage/v2/x")).isFalse();
    assertThat(m("/")).isFalse();
  }
}
