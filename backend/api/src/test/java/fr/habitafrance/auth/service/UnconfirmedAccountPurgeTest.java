package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.config.PurgeProperties;
import fr.habitafrance.auth.repository.AccountPurgeRepository;
import java.time.Duration;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

/**
 * E4d: a purga repete lotes enquanto vierem cheios (a fila pode ser maior que um lote), com teto de
 * rodadas por execução; só devolve CONTAGENS.
 */
@ExtendWith(MockitoExtension.class)
class UnconfirmedAccountPurgeTest {
  @Mock AccountPurgeRepository repo;

  private DefaultUnconfirmedAccountPurge service() {
    return new DefaultUnconfirmedAccountPurge(repo, new PurgeProperties(7, 500));
  }

  @Test
  void usa_a_janela_e_o_lote_da_configuracao_e_para_no_lote_parcial() {
    when(repo.purgeUnconfirmed(Duration.ofDays(7), 500)).thenReturn(500, 500, 200);
    assertThat(service().purge()).isEqualTo(1200);
    verify(repo, times(3)).purgeUnconfirmed(Duration.ofDays(7), 500);
  }

  @Test
  void nada_para_purgar_chama_uma_vez_e_devolve_zero() {
    when(repo.purgeUnconfirmed(any(), anyInt())).thenReturn(0);
    assertThat(service().purge()).isZero();
    verify(repo, times(1)).purgeUnconfirmed(any(), anyInt());
  }

  @Test
  void teto_de_rodadas_evita_laco_infinito_se_o_banco_sempre_devolver_lote_cheio() {
    when(repo.purgeUnconfirmed(any(), anyInt())).thenReturn(500);
    assertThat(service().purge()).isEqualTo(500 * DefaultUnconfirmedAccountPurge.MAX_ROUNDS);
    verify(repo, times(DefaultUnconfirmedAccountPurge.MAX_ROUNDS))
        .purgeUnconfirmed(any(), anyInt());
  }
}
