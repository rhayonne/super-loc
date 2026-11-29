package fr.habitafrance.auth.security;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.MACSigner;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.IssuedAccess;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Base64;
import java.util.Date;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class JwtAccessTokenTest {
  private static final String SEGREDO =
      "x".repeat(64) + "-segredo-de-teste-que-nunca-vai-a-producao";
  private static final Instant AGORA = Instant.parse("2026-11-29T12:00:00Z");

  private final Clock relogio = Clock.fixed(AGORA, ZoneOffset.UTC);
  private final JwtAccessTokenService servico = new JwtAccessTokenService(SEGREDO, 900, relogio);
  private final UserId usuario = new UserId(UUID.randomUUID());
  private final SessionId sessao = new SessionId(UUID.randomUUID());

  private IssuedAccess emite() {
    return servico.issue(usuario, sessao, Email.of("a@b.fr"));
  }

  private String assina(JWSAlgorithm alg, String segredo, JWTClaimsSet.Builder b) throws Exception {
    SignedJWT jwt = new SignedJWT(new JWSHeader(alg), b.build());
    jwt.sign(new MACSigner(segredo.getBytes(StandardCharsets.UTF_8)));
    return jwt.serialize();
  }

  private JWTClaimsSet.Builder validos() {
    return new JWTClaimsSet.Builder()
        .subject(usuario.toString())
        .audience("authenticated")
        .claim("role", "authenticated")
        .claim("session_id", sessao.toString())
        .issueTime(Date.from(AGORA))
        .expirationTime(Date.from(AGORA.plusSeconds(900)));
  }

  @Test
  void emite_claims_obrigatorios_do_contrato_e_nenhum_metadado() throws Exception {
    IssuedAccess a = emite();
    SignedJWT jwt = SignedJWT.parse(a.token().value());
    Map<String, Object> c = jwt.getJWTClaimsSet().getClaims();
    assertThat(jwt.getHeader().getAlgorithm()).isEqualTo(JWSAlgorithm.HS256);
    assertThat(c)
        .containsEntry("sub", usuario.toString())
        .containsEntry("role", "authenticated")
        .containsEntry("session_id", sessao.toString())
        .containsEntry("email", "a@b.fr");
    assertThat(jwt.getJWTClaimsSet().getAudience()).containsExactly("authenticated");
    assertThat(c.keySet())
        .doesNotContain("user_metadata", "app_metadata", "needs_completion", "type_code");
    assertThat(a.expiresIn()).isEqualTo(900);
    assertThat(a.expiresAt()).isEqualTo(AGORA.getEpochSecond() + 900);
    assertThat(jwt.getJWTClaimsSet().getExpirationTime().toInstant())
        .isEqualTo(AGORA.plusSeconds(900));
  }

  @Test
  void verifica_o_que_ele_mesmo_emitiu() {
    Optional<AuthenticatedPrincipal> p = servico.verify(emite().token().value());
    assertThat(p).isPresent();
    assertThat(p.get().userId()).isEqualTo(usuario.value());
    assertThat(p.get().sessionId()).isEqualTo(sessao.value());
  }

  @Test
  void recusa_alg_none() {
    String cab =
        Base64.getUrlEncoder().withoutPadding().encodeToString("{\"alg\":\"none\"}".getBytes());
    String corpo =
        Base64.getUrlEncoder()
            .withoutPadding()
            .encodeToString(
                ("{\"sub\":\""
                        + usuario
                        + "\",\"role\":\"authenticated\",\"aud\":\"authenticated\","
                        + "\"session_id\":\""
                        + sessao
                        + "\",\"exp\":"
                        + (AGORA.getEpochSecond() + 900)
                        + "}")
                    .getBytes());
    assertThat(servico.verify(cab + "." + corpo + ".")).isEmpty();
  }

  @Test
  void recusa_assinatura_de_outra_chave() throws Exception {
    assertThat(servico.verify(assina(JWSAlgorithm.HS256, "y".repeat(80), validos()))).isEmpty();
  }

  @Test
  void recusa_outro_algoritmo_mesmo_com_a_chave_certa() throws Exception {
    assertThat(servico.verify(assina(JWSAlgorithm.HS384, SEGREDO, validos()))).isEmpty();
  }

  @Test
  void aceita_o_token_valido_assinado_externamente() throws Exception {
    assertThat(servico.verify(assina(JWSAlgorithm.HS256, SEGREDO, validos()))).isPresent();
  }

  @Test
  void recusa_expirado_e_audiencia_errada() throws Exception {
    assertThat(
            servico.verify(
                assina(
                    JWSAlgorithm.HS256,
                    SEGREDO,
                    validos().expirationTime(Date.from(AGORA.minusSeconds(120))))))
        .isEmpty();
    assertThat(servico.verify(assina(JWSAlgorithm.HS256, SEGREDO, validos().audience("outra"))))
        .isEmpty();
  }

  @Test
  void recusa_papel_que_nao_e_authenticated_session_id_ausente_ou_sub_invalido() throws Exception {
    assertThat(
            servico.verify(
                assina(JWSAlgorithm.HS256, SEGREDO, validos().claim("role", "service_role"))))
        .isEmpty();
    assertThat(servico.verify(assina(JWSAlgorithm.HS256, SEGREDO, validos().claim("role", "anon"))))
        .isEmpty();
    assertThat(
            servico.verify(
                assina(JWSAlgorithm.HS256, SEGREDO, validos().claim("session_id", null))))
        .isEmpty();
    assertThat(
            servico.verify(
                assina(JWSAlgorithm.HS256, SEGREDO, validos().claim("session_id", "nao-uuid"))))
        .isEmpty();
    assertThat(servico.verify(assina(JWSAlgorithm.HS256, SEGREDO, validos().subject("nao-uuid"))))
        .isEmpty();
  }

  @Test
  void recusa_lixo_e_nulo() {
    assertThat(servico.verify("isto.nao.e-um-jwt")).isEmpty();
    assertThat(servico.verify("")).isEmpty();
    assertThat(servico.verify(null)).isEmpty();
  }

  @Test
  void exige_segredo_forte() {
    assertThatThrownBy(() -> new JwtAccessTokenService("curto", 900, relogio))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void propriedades_validam_o_segredo_minimo_de_64_bytes() {
    assertThatThrownBy(() -> new AuthProperties("x".repeat(63), 900, 30, 10, 5, 900, 86400, null))
        .isInstanceOf(IllegalArgumentException.class);
  }
}
