package fr.habitafrance.edl.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.edl.model.EdlContext;
import fr.habitafrance.edl.repository.EdlRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.support.Edls;
import fr.habitafrance.support.Pessoas;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class DefaultEdlAccessTest {
  @Mock EdlRepository edls;
  private final UserId quem = Pessoas.novoId();

  @Test
  void visivel_devolve_o_contexto() {
    EdlContext e = Edls.base(Pessoas.novoId(), Optional.empty());
    when(edls.isVisibleTo(quem, 42)).thenReturn(true);
    when(edls.context(42)).thenReturn(Optional.of(e));
    assertThat(new DefaultEdlAccess(edls).visibleContext(quem, 42)).isSameAs(e);
  }

  @Test
  void invisivel_e_403_e_o_contexto_nem_e_lido() {
    when(edls.isVisibleTo(quem, 42)).thenReturn(false);
    assertThatThrownBy(() -> new DefaultEdlAccess(edls).visibleContext(quem, 42))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    verify(edls, never()).context(42);
  }

  @Test
  void sumiu_entre_as_duas_leituras_e_404() {
    when(edls.isVisibleTo(quem, 42)).thenReturn(true);
    when(edls.context(42)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> new DefaultEdlAccess(edls).visibleContext(quem, 42))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
  }

  @Test
  void delega_preneur_e_contagem() {
    when(edls.isPreneur(42, quem)).thenReturn(true);
    when(edls.contractCountOf(quem)).thenReturn(3L);
    assertThat(new DefaultEdlAccess(edls).isPreneur(42, quem)).isTrue();
    assertThat(new DefaultEdlAccess(edls).contractCountOf(quem)).isEqualTo(3L);
  }
}
