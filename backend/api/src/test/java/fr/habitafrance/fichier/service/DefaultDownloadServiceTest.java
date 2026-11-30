package fr.habitafrance.fichier.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.SignedRead;
import fr.habitafrance.fichier.model.StoredFile;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import fr.habitafrance.shared.ratelimit.Throttle;
import java.time.Clock;
import java.time.Duration;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class DefaultDownloadServiceTest {
  private final Clock clock = Fixtures.clockAt("2026-12-01T10:00:00Z");
  private final InMemoryFileStore store = new InMemoryFileStore();
  private final FileAuthorizer authorizer = mock(FileAuthorizer.class);
  private final UserId me = new UserId(UUID.randomUUID());
  private final DefaultDownloadService service =
      new DefaultDownloadService(
          authorizer, store, new Throttle(new InMemoryRateLimiter(clock, 100)), Fixtures.props());

  private String sigPath() {
    return "signatures/" + me + "/s.png";
  }

  private String edlPath() {
    return "etat_de_lieux/42/murs/" + me + "/a.jpg";
  }

  @Test
  void leitura_autorizada_devolve_o_fluxo_do_arquivo() throws Exception {
    store.put(BucketName.DOCUMENTS, sigPath(), new byte[] {1, 2, 3}, "image/png");
    try (StoredFile f = service.open(me, BucketName.DOCUMENTS, sigPath()).file()) {
      assertThat(f.content().readAllBytes()).containsExactly(1, 2, 3);
      assertThat(f.contentType()).isEqualTo("image/png");
      assertThat(f.size()).isEqualTo(3);
    }
  }

  @Test
  void leitura_informa_se_o_conteudo_e_sensivel_para_o_cache_da_resposta() throws Exception {
    store.put(BucketName.DOCUMENTS, sigPath(), new byte[] {1}, "image/png");
    store.put(BucketName.DOCUMENTS, edlPath(), new byte[] {1}, "image/jpeg");
    try (var a = service.open(me, BucketName.DOCUMENTS, sigPath()).file()) {
      assertThat(service.open(me, BucketName.DOCUMENTS, sigPath()).cacheControl())
          .isEqualTo("no-store");
    }
    try (var b = service.open(me, BucketName.DOCUMENTS, edlPath()).file()) {
      assertThat(service.open(me, BucketName.DOCUMENTS, edlPath()).cacheControl())
          .isEqualTo("private, max-age=3600");
    }
  }

  @Test
  void sem_permissao_403_e_o_armazenamento_nem_e_consultado() {
    doThrow(new ApiException(ErrorCode.FORBIDDEN)).when(authorizer).requireRead(any(), any());
    store.put(BucketName.DOCUMENTS, sigPath(), new byte[] {1}, "image/png");
    assertThatThrownBy(() -> service.open(me, BucketName.DOCUMENTS, sigPath()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    assertThat(store.calls).isEmpty();
  }

  @Test
  void permitido_mas_inexistente_e_404() {
    assertThatThrownBy(() -> service.open(me, BucketName.DOCUMENTS, sigPath()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
  }

  @Test
  void caminho_invalido_e_400() {
    assertThatThrownBy(() -> service.open(me, BucketName.DOCUMENTS, "../x"))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
    assertThatThrownBy(
            () -> service.open(me, BucketName.DOCUMENTS, "etat_de_lieux/abc/murs/x/a.jpg"))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
  }

  @Test
  void url_assinada_so_para_conteudo_nao_sensivel_com_validade_curta() {
    SignedRead r = service.sign(me, BucketName.DOCUMENTS, edlPath(), 120);
    assertThat(r.expiresInSeconds()).isEqualTo(120);
    assertThat(r.url()).contains("get=1");
    assertThat(store.lastTtl).isEqualTo(Duration.ofSeconds(120));
  }

  @Test
  void validade_pedida_e_limitada_ao_maximo_e_ao_minimo() {
    assertThat(service.sign(me, BucketName.DOCUMENTS, edlPath(), 99999).expiresInSeconds())
        .isEqualTo(600);
    assertThat(service.sign(me, BucketName.DOCUMENTS, edlPath(), 0).expiresInSeconds())
        .isEqualTo(60);
    assertThat(service.sign(me, BucketName.DOCUMENTS, edlPath(), -3).expiresInSeconds())
        .isEqualTo(60);
  }

  @Test
  void assinatura_cofre_e_foto_publica_nunca_recebem_url_reutilizavel() {
    assertThatThrownBy(() -> service.sign(me, BucketName.DOCUMENTS, sigPath(), 60))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.PRESIGN_NOT_ALLOWED));
    assertThatThrownBy(() -> service.sign(me, BucketName.DOCUMENTS, "coffre/" + me + "/d.pdf", 60))
        .isInstanceOf(ApiException.class);
    assertThatThrownBy(
            () ->
                service.sign(
                    me, BucketName.DOCUMENTS, "etat_de_lieux/42/signatures/" + me + "/s.png", 60))
        .isInstanceOf(ApiException.class);
    assertThatThrownBy(() -> service.sign(me, BucketName.PHOTOS, "chambres/" + me + "/a.jpg", 60))
        .isInstanceOf(ApiException.class);
    assertThat(store.calls).isEmpty();
  }

  @Test
  void assinar_sem_permissao_e_403_antes_de_dizer_qualquer_coisa_sobre_o_tipo() {
    doThrow(new ApiException(ErrorCode.FORBIDDEN)).when(authorizer).requireRead(any(), any());
    assertThatThrownBy(() -> service.sign(me, BucketName.DOCUMENTS, sigPath(), 60))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.FORBIDDEN));
  }

  @Test
  void excesso_de_leituras_vira_429() {
    DefaultDownloadService curto =
        new DefaultDownloadService(
            authorizer,
            store,
            new Throttle(new InMemoryRateLimiter(clock, 100)),
            Fixtures.props(1));
    curto.sign(me, BucketName.DOCUMENTS, edlPath(), 60);
    assertThatThrownBy(() -> curto.sign(me, BucketName.DOCUMENTS, edlPath(), 60))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
  }
}
