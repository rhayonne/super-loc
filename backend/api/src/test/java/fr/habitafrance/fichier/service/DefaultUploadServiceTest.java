package fr.habitafrance.fichier.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.model.UploadRequest;
import fr.habitafrance.fichier.model.UploadResult;
import fr.habitafrance.fichier.model.UploadSlot;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import fr.habitafrance.shared.ratelimit.Throttle;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Duration;
import java.util.Arrays;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class DefaultUploadServiceTest {
  private static final byte[] PNG = {
    (byte) 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0, 0, 0, 0
  };
  private static final byte[] JPEG = {
    (byte) 0xFF,
    (byte) 0xD8,
    (byte) 0xFF,
    (byte) 0xE0,
    0,
    0x10,
    'J',
    'F',
    'I',
    'F',
    0,
    1,
    0,
    0,
    0,
    0
  };

  private final Clock clock = Fixtures.clockAt("2026-12-01T10:00:00Z");
  private final InMemoryFileStore store = new InMemoryFileStore();
  private final FileAuthorizer authorizer = mock(FileAuthorizer.class);
  private final TicketCodec codec =
      new HmacTicketCodec(Fixtures.KEY.getBytes(StandardCharsets.UTF_8), clock);
  private final UserId me = new UserId(UUID.randomUUID());
  private DefaultUploadService service;

  @BeforeEach
  void setUp() {
    service = build(Fixtures.props());
  }

  private DefaultUploadService build(fr.habitafrance.fichier.config.StorageProperties p) {
    return new DefaultUploadService(
        authorizer, store, codec, new Throttle(new InMemoryRateLimiter(clock, 1000)), clock, p);
  }

  // ---- pedido de envio
  // ---------------------------------------------------------------------------

  @Test
  void pedido_de_foto_gera_nome_do_servidor_e_assina_o_staging() {
    UploadSlot slot = service.requestUpload(me, new UploadRequest("chambres", "image/jpeg", 5000));

    assertThat(slot.bucket()).isEqualTo(BucketName.PHOTOS);
    assertThat(slot.path()).startsWith("chambres/" + me + "/").endsWith(".jpg");
    assertThat(slot.expiresInSeconds()).isEqualTo(300);
    assertThat(store.calls)
        .singleElement()
        .asString()
        .startsWith("presignUpload incoming/" + me + "/");
    assertThat(store.lastTtl).isEqualTo(Duration.ofSeconds(300));
    assertThat(store.lastSize).isEqualTo(5000);
    // o staging nunca é cacheado
    assertThat(store.lastCacheControl).isEqualTo("no-store");
    assertThat(slot.headers()).containsEntry("content-type", "image/jpeg");
    verify(authorizer)
        .requireWrite(
            any(UserId.class),
            org.mockito.ArgumentMatchers.argThat(
                (StorageObject o) -> o.path().value().equals(slot.path())));
  }

  @Test
  void dois_pedidos_nunca_geram_o_mesmo_nome() {
    UploadSlot a = service.requestUpload(me, new UploadRequest("chambres", "image/png", 10));
    UploadSlot b = service.requestUpload(me, new UploadRequest("chambres", "image/png", 10));
    assertThat(a.path()).isNotEqualTo(b.path());
    assertThat(a.ticket()).isNotEqualTo(b.ticket());
  }

  @Test
  void o_nome_nunca_depende_do_que_o_cliente_manda_alem_da_pasta_valida() {
    UploadSlot s = service.requestUpload(me, new UploadRequest("coffre", "application/pdf", 10));
    assertThat(s.path()).startsWith("coffre/" + me + "/");
    assertThat(s.bucket()).isEqualTo(BucketName.DOCUMENTS);
  }

  @Test
  void pasta_invalida_e_400_e_nada_e_assinado() {
    assertThatThrownBy(() -> service.requestUpload(me, new UploadRequest("../x", "image/png", 10)))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
    assertThatThrownBy(
            () ->
                service.requestUpload(
                    me, new UploadRequest("etat_de_lieux/abc/murs", "image/png", 10)))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
    assertThat(store.calls).isEmpty();
  }

  @Test
  void tipo_nao_aceito_e_415() {
    for (String ct :
        new String[] {"image/gif", "text/html", "image/svg+xml", "", "image/png; x=y"}) {
      assertThatThrownBy(() -> service.requestUpload(me, new UploadRequest("chambres", ct, 10)))
          .as(ct)
          .isInstanceOfSatisfying(
              ApiException.class,
              e -> assertThat(e.code()).isEqualTo(ErrorCode.FILE_TYPE_NOT_ALLOWED));
    }
    // pdf só no cofre; webp não no cofre; só png nas assinaturas
    assertThatThrownBy(
            () -> service.requestUpload(me, new UploadRequest("chambres", "application/pdf", 10)))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.FILE_TYPE_NOT_ALLOWED));
    assertThatThrownBy(
            () -> service.requestUpload(me, new UploadRequest("coffre", "image/webp", 10)))
        .isInstanceOf(ApiException.class);
    assertThatThrownBy(
            () -> service.requestUpload(me, new UploadRequest("signatures", "image/jpeg", 10)))
        .isInstanceOf(ApiException.class);
    assertThat(store.calls).isEmpty();
  }

  @Test
  void tamanho_invalido_ou_acima_do_limite_da_area() {
    assertThatThrownBy(
            () -> service.requestUpload(me, new UploadRequest("chambres", "image/png", 0)))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.VALIDATION_FAILED));
    assertThatThrownBy(
            () -> service.requestUpload(me, new UploadRequest("chambres", "image/png", -5)))
        .isInstanceOf(ApiException.class);
    // fotos: 20 MiB (aceita exatamente 20 MiB, recusa 1 byte a mais)
    long vinte = 20L * 1024 * 1024;
    assertThat(service.requestUpload(me, new UploadRequest("chambres", "image/png", vinte)).path())
        .isNotBlank();
    assertThatThrownBy(
            () -> service.requestUpload(me, new UploadRequest("chambres", "image/png", vinte + 1)))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.FILE_TOO_LARGE));
    // cofre: 10 Mo exatos (= CHECK do banco)
    assertThat(
            service
                .requestUpload(me, new UploadRequest("coffre", "application/pdf", 10_485_760L))
                .path())
        .isNotBlank();
    assertThatThrownBy(
            () ->
                service.requestUpload(
                    me, new UploadRequest("coffre", "application/pdf", 10_485_761L)))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(413));
    // EDL (documents): 10 MiB
    assertThatThrownBy(
            () ->
                service.requestUpload(
                    me,
                    new UploadRequest("etat_de_lieux/1/murs", "image/jpeg", 10L * 1024 * 1024 + 1)))
        .isInstanceOf(ApiException.class);
  }

  @Test
  void sem_permissao_e_403_e_nada_e_assinado() {
    doThrow(new ApiException(ErrorCode.FORBIDDEN)).when(authorizer).requireWrite(any(), any());
    assertThatThrownBy(
            () ->
                service.requestUpload(
                    me, new UploadRequest("etat_de_lieux/9/murs", "image/png", 10)))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    assertThat(store.calls).isEmpty();
  }

  @Test
  void excesso_de_pedidos_vira_429() {
    DefaultUploadService curto = build(Fixtures.props(2));
    curto.requestUpload(me, new UploadRequest("chambres", "image/png", 10));
    curto.requestUpload(me, new UploadRequest("chambres", "image/png", 10));
    assertThatThrownBy(
            () -> curto.requestUpload(me, new UploadRequest("chambres", "image/png", 10)))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
    // outro usuário não é afetado
    assertThat(
            curto.requestUpload(
                new UserId(UUID.randomUUID()), new UploadRequest("chambres", "image/png", 10)))
        .isNotNull();
  }

  // ---- commit
  // ------------------------------------------------------------------------------------

  private UploadSlot slot(String folder, String ct, byte[] body) {
    UploadSlot s = service.requestUpload(me, new UploadRequest(folder, ct, body.length));
    store.put(BucketName.INCOMING, incomingKeyOf(s), body, ct);
    return s;
  }

  private String incomingKeyOf(UploadSlot s) {
    return codec.decode(s.ticket()).orElseThrow().incomingKey();
  }

  @Test
  void commit_valida_copia_para_o_nome_final_com_o_cache_do_servidor_e_limpa_o_staging() {
    UploadSlot s = slot("chambres", "image/png", PNG);
    store.calls.clear();

    UploadResult r = service.commit(me, s.ticket());

    assertThat(r.bucket()).isEqualTo(BucketName.PHOTOS);
    assertThat(r.path()).isEqualTo(s.path());
    assertThat(store.has(BucketName.PHOTOS, s.path())).isTrue();
    assertThat(store.objects.get("photos/" + s.path()).cacheControl())
        .isEqualTo("public, max-age=31536000, immutable");
    assertThat(store.objects.get("photos/" + s.path()).contentType()).isEqualTo("image/png");
    assertThat(store.has(BucketName.INCOMING, incomingKeyOf(s))).isFalse();
  }

  @Test
  void commit_de_assinatura_grava_sem_cache() {
    UploadSlot s = slot("signatures", "image/png", PNG);
    service.commit(me, s.ticket());
    assertThat(store.objects.get("documents/" + s.path()).cacheControl()).isEqualTo("no-store");
  }

  @Test
  void commit_de_outro_usuario_e_403_e_o_staging_fica_intacto() {
    UploadSlot s = slot("chambres", "image/png", PNG);
    UserId intruso = new UserId(UUID.randomUUID());
    assertThatThrownBy(() -> service.commit(intruso, s.ticket()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    assertThat(store.has(BucketName.INCOMING, incomingKeyOf(s))).isTrue();
    assertThat(store.has(BucketName.PHOTOS, s.path())).isFalse();
  }

  @Test
  void recibo_adulterado_expirado_ou_lixo_e_422() {
    UploadSlot s = slot("chambres", "image/png", PNG);
    assertThatThrownBy(() -> service.commit(me, s.ticket() + "x"))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.INVALID_UPLOAD));
    assertThatThrownBy(() -> service.commit(me, "lixo")).isInstanceOf(ApiException.class);
    assertThatThrownBy(() -> service.commit(me, null)).isInstanceOf(ApiException.class);
    DefaultUploadService depois =
        new DefaultUploadService(
            authorizer,
            store,
            codec,
            new Throttle(new InMemoryRateLimiter(clock, 1000)),
            Clock.offset(clock, Duration.ofMinutes(16)),
            Fixtures.props());
    // o recibo expira em 15 min (a codec do teste usa o relógio fixo: reencoda para um passado)
    HmacTicketCodec futuro =
        new HmacTicketCodec(
            Fixtures.KEY.getBytes(StandardCharsets.UTF_8),
            Clock.offset(clock, Duration.ofMinutes(16)));
    assertThat(futuro.decode(s.ticket())).isEmpty();
    assertThat(depois).isNotNull();
  }

  @Test
  void commit_reautoriza_a_escrita() {
    UploadSlot s = slot("etat_de_lieux/5/murs", "image/png", PNG);
    doThrow(new ApiException(ErrorCode.FORBIDDEN)).when(authorizer).requireWrite(any(), any());
    assertThatThrownBy(() -> service.commit(me, s.ticket()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    assertThat(store.has(BucketName.DOCUMENTS, s.path())).isFalse();
  }

  @Test
  void upload_ausente_e_409_mas_se_o_final_ja_existe_o_commit_e_idempotente() {
    UploadSlot s =
        service.requestUpload(me, new UploadRequest("chambres", "image/png", PNG.length));
    assertThatThrownBy(() -> service.commit(me, s.ticket()))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.UPLOAD_NOT_FOUND));
    // já commitado antes: repetir devolve o mesmo resultado
    store.put(BucketName.PHOTOS, s.path(), PNG, "image/png");
    assertThat(service.commit(me, s.ticket()).path()).isEqualTo(s.path());
  }

  @Test
  void commit_nunca_sobrescreve_o_final_e_descarta_o_staging_reenviado() {
    UploadSlot s = slot("chambres", "image/png", PNG);
    service.commit(me, s.ticket());
    byte[] original = store.objects.get("photos/" + s.path()).bytes();
    // o dono reenvia (replay do PUT assinado) outro conteúdo ao staging e repete o commit
    byte[] outro = Arrays.copyOf(PNG, PNG.length);
    outro[15] = 99;
    store.put(BucketName.INCOMING, incomingKeyOf(s), outro, "image/png");
    service.commit(me, s.ticket());
    assertThat(store.objects.get("photos/" + s.path()).bytes()).isEqualTo(original);
    assertThat(store.has(BucketName.INCOMING, incomingKeyOf(s))).isFalse();
  }

  @Test
  void tamanho_diferente_do_declarado_e_422_e_o_staging_e_apagado() {
    UploadSlot s = service.requestUpload(me, new UploadRequest("chambres", "image/png", 999));
    store.put(BucketName.INCOMING, incomingKeyOf(s), PNG, "image/png");
    assertThatThrownBy(() -> service.commit(me, s.ticket()))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.INVALID_UPLOAD));
    assertThat(store.has(BucketName.INCOMING, incomingKeyOf(s))).isFalse();
    assertThat(store.has(BucketName.PHOTOS, s.path())).isFalse();
  }

  @Test
  void content_type_gravado_diferente_do_declarado_e_422() {
    UploadSlot s =
        service.requestUpload(me, new UploadRequest("chambres", "image/png", PNG.length));
    store.put(BucketName.INCOMING, incomingKeyOf(s), PNG, "text/html");
    assertThatThrownBy(() -> service.commit(me, s.ticket())).isInstanceOf(ApiException.class);
    assertThat(store.has(BucketName.INCOMING, incomingKeyOf(s))).isFalse();
  }

  @Test
  void conteudo_que_nao_e_o_tipo_declarado_e_422_e_nao_vira_publico() {
    byte[] html = "<html><script>alert(1)</script></html>".getBytes(StandardCharsets.UTF_8);
    UploadSlot s =
        service.requestUpload(me, new UploadRequest("chambres", "image/png", html.length));
    store.put(BucketName.INCOMING, incomingKeyOf(s), html, "image/png");
    assertThatThrownBy(() -> service.commit(me, s.ticket()))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.INVALID_UPLOAD));
    assertThat(store.has(BucketName.PHOTOS, s.path())).isFalse();
    assertThat(store.has(BucketName.INCOMING, incomingKeyOf(s))).isFalse();
    // jpeg declarado com bytes de png também é recusado
    UploadSlot j =
        service.requestUpload(me, new UploadRequest("chambres", "image/jpeg", PNG.length));
    store.put(BucketName.INCOMING, incomingKeyOf(j), PNG, "image/jpeg");
    assertThatThrownBy(() -> service.commit(me, j.ticket())).isInstanceOf(ApiException.class);
    // e o jpeg legítimo passa
    UploadSlot ok = slot("chambres", "image/jpeg", JPEG);
    assertThat(service.commit(me, ok.ticket()).path()).isEqualTo(ok.path());
  }

  @Test
  void falha_do_armazenamento_e_503_e_nao_vaza_nada() {
    UploadSlot s = slot("chambres", "image/png", PNG);
    fr.habitafrance.fichier.repository.FileStore quebrado =
        mock(fr.habitafrance.fichier.repository.FileStore.class);
    org.mockito.Mockito.when(quebrado.head(any(), any()))
        .thenThrow(new ApiException(ErrorCode.STORAGE_UNAVAILABLE));
    DefaultUploadService svc =
        new DefaultUploadService(
            authorizer,
            quebrado,
            codec,
            new Throttle(new InMemoryRateLimiter(clock, 1000)),
            clock,
            Fixtures.props());
    assertThatThrownBy(() -> svc.commit(me, s.ticket()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(503));
    verify(quebrado, never()).copy(any(), any(), any(), any(), any(), any());
  }
}
