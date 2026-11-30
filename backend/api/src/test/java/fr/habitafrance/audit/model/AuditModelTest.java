package fr.habitafrance.audit.model;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.edl.model.EdlContext;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import org.junit.jupiter.api.Test;

class AuditModelTest {
  private static EdlContext edl(String montant, Optional<UserId> loc) {
    return new EdlContext(
        42,
        "entree",
        "privative",
        "individuel",
        UserId.of("11111111-1111-1111-1111-111111111111"),
        loc,
        OptionalLong.empty(),
        "2026-12-01",
        null,
        montant,
        "doc:signatures/a.png",
        null,
        "2026-11-29T12:00:00.123456+00:00",
        null,
        false,
        false,
        "",
        "",
        "",
        "",
        List.of(),
        0);
  }

  /** Valor calculado FORA do Java (python hashlib) com o formato das edge functions (Deno). */
  @Test
  void impressao_digital_identica_a_da_edge_function_golden() {
    EdlContext e = edl("450.00", Optional.of(UserId.of("22222222-2222-2222-2222-222222222222")));
    assertThat(SignatureFingerprint.of("edl", e))
        .isEqualTo("ccd67c6f7d84f57d91b01f86af40001e676b470e806ee7af178bdd9e3c48c64e");
  }

  @Test
  void documento_e_dados_diferentes_mudam_o_hash_e_nulos_viram_vazio() {
    EdlContext e = edl("450.00", Optional.empty());
    String a = SignatureFingerprint.of("edl", e);
    assertThat(SignatureFingerprint.of("bail", e)).isNotEqualTo(a);
    assertThat(SignatureFingerprint.of("edl", edl("451", Optional.empty()))).isNotEqualTo(a);
    assertThat(a).hasSize(64).matches("[0-9a-f]+");
  }

  @Test
  void numero_imita_o_number_do_javascript() {
    assertThat(SignatureFingerprint.numero("450.00")).isEqualTo("450");
    assertThat(SignatureFingerprint.numero("450.50")).isEqualTo("450.5");
    assertThat(SignatureFingerprint.numero("0.00")).isEqualTo("0");
    assertThat(SignatureFingerprint.numero("1200")).isEqualTo("1200");
    assertThat(SignatureFingerprint.numero(null)).isEmpty();
    assertThat(SignatureFingerprint.numero(" ")).isEmpty();
  }

  @Test
  void user_agent_aparelho_e_navegador() {
    UserAgentInfo chromeWin =
        UserAgentInfo.parse(
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36");
    assertThat(chromeWin.device()).isEqualTo("Windows");
    assertThat(chromeWin.browser()).isEqualTo("Chrome");
    assertThat(UserAgentInfo.parse("Mozilla/5.0 (iPhone; CPU iPhone OS 17) Safari/604").device())
        .isEqualTo("iPhone");
    assertThat(UserAgentInfo.parse("(iPad)").device()).isEqualTo("iPad");
    assertThat(UserAgentInfo.parse("(Linux; Android 14) Chrome/1").device()).isEqualTo("Android");
    assertThat(UserAgentInfo.parse("(X11; CrOS x86_64)").device()).isEqualTo("ChromeOS");
    assertThat(UserAgentInfo.parse("(Macintosh; Intel Mac OS X 10_15)").device()).isEqualTo("Mac");
    assertThat(UserAgentInfo.parse("(X11; Linux x86_64) Firefox/121").device()).isEqualTo("Linux");
    assertThat(UserAgentInfo.parse("(X11; Linux x86_64) Firefox/121").browser())
        .isEqualTo("Firefox");
    assertThat(UserAgentInfo.parse("Chrome/1 Edg/2").browser()).isEqualTo("Edge");
    assertThat(UserAgentInfo.parse("Chrome/1 OPR/2").browser()).isEqualTo("Opera");
    assertThat(UserAgentInfo.parse("YaBrowser/1").browser()).isEqualTo("Yandex");
    assertThat(UserAgentInfo.parse("SamsungBrowser/1 Chrome/2").browser()).isEqualTo("Samsung");
    assertThat(UserAgentInfo.parse("Version/17 Safari/605").browser()).isEqualTo("Safari");
    assertThat(UserAgentInfo.parse(null)).isEqualTo(new UserAgentInfo("Inconnu", "Inconnu"));
    assertThat(UserAgentInfo.parse("curl/8")).isEqualTo(new UserAgentInfo("Inconnu", "Inconnu"));
  }

  @Test
  void papel_de_assinante() {
    assertThat(SignerRole.parse("proprietaire")).contains(SignerRole.PROPRIETAIRE);
    assertThat(SignerRole.parse("locataire")).contains(SignerRole.LOCATAIRE);
    assertThat(SignerRole.parse("admin")).isEmpty();
    assertThat(SignerRole.parse(null)).isEmpty();
  }
}
