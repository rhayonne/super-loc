package fr.habitafrance.fichier.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.argThat;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import fr.habitafrance.shared.ratelimit.Throttle;
import java.time.Clock;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class DefaultRemovalServiceTest {
  private final Clock clock = Fixtures.clockAt("2026-12-01T10:00:00Z");
  private final InMemoryFileStore store = new InMemoryFileStore();
  private final FileAuthorizer authorizer = mock(FileAuthorizer.class);
  private final UserId me = new UserId(UUID.randomUUID());
  private final DefaultRemovalService service =
      new DefaultRemovalService(
          authorizer, store, new Throttle(new InMemoryRateLimiter(clock, 100)), Fixtures.props());

  private String p(String n) {
    return "chambres/" + me + "/" + n + ".jpg";
  }

  @Test
  void remove_cada_caminho_autorizado_e_devolve_os_nomes() {
    store.put(BucketName.PHOTOS, p("a"), new byte[] {1}, "image/jpeg");
    store.put(BucketName.PHOTOS, p("b"), new byte[] {1}, "image/jpeg");
    List<String> r = service.remove(me, BucketName.PHOTOS, List.of(p("a"), p("b")));
    assertThat(r).containsExactly(p("a"), p("b"));
    assertThat(store.objects).isEmpty();
  }

  @Test
  void remover_o_que_nao_existe_nao_e_erro() {
    assertThat(service.remove(me, BucketName.PHOTOS, List.of(p("nada"))))
        .containsExactly(p("nada"));
  }

  @Test
  void tudo_ou_nada_um_caminho_negado_impede_a_remocao_dos_outros() {
    store.put(BucketName.PHOTOS, p("a"), new byte[] {1}, "image/jpeg");
    String alheio = "chambres/" + UUID.randomUUID() + "/x.jpg";
    store.put(BucketName.PHOTOS, alheio, new byte[] {1}, "image/jpeg");
    doThrow(new ApiException(ErrorCode.FORBIDDEN))
        .when(authorizer)
        .requireDelete(any(), argThat((StorageObject o) -> o.path().value().equals(alheio)));
    assertThatThrownBy(() -> service.remove(me, BucketName.PHOTOS, List.of(p("a"), alheio)))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    assertThat(store.objects).hasSize(2);
  }

  @Test
  void lista_vazia_grande_demais_ou_com_caminho_invalido_e_400() {
    assertThatThrownBy(() -> service.remove(me, BucketName.PHOTOS, List.of()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
    assertThatThrownBy(() -> service.remove(me, BucketName.PHOTOS, null))
        .isInstanceOf(ApiException.class);
    List<String> muitos = new ArrayList<>();
    for (int i = 0; i < 101; i++) {
      muitos.add(p("x" + i));
    }
    assertThatThrownBy(() -> service.remove(me, BucketName.PHOTOS, muitos))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
    assertThatThrownBy(() -> service.remove(me, BucketName.PHOTOS, List.of("../x")))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
    assertThat(store.calls).isEmpty();
  }

  @Test
  void excesso_de_pedidos_vira_429() {
    DefaultRemovalService curto =
        new DefaultRemovalService(
            authorizer,
            store,
            new Throttle(new InMemoryRateLimiter(clock, 100)),
            Fixtures.props(1));
    curto.remove(me, BucketName.PHOTOS, List.of(p("a")));
    assertThatThrownBy(() -> curto.remove(me, BucketName.PHOTOS, List.of(p("a"))))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
  }
}
