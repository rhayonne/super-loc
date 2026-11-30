package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.verify;

import java.time.Duration;
import org.junit.jupiter.api.Test;
import org.mockito.Mockito;

/** E4d: o gancho do agendador (E10) só delega — sem agendar nada por conta própria. */
class UnconfirmedAccountPurgeTaskTest {
  @Test
  void expoe_nome_e_periodo_e_run_delega_ao_servico() {
    UnconfirmedAccountPurge purge = Mockito.mock(UnconfirmedAccountPurge.class);
    UnconfirmedAccountPurgeTask task = new UnconfirmedAccountPurgeTask(purge);
    assertThat(task.name()).isEqualTo("purge-unconfirmed-accounts");
    assertThat(task.every()).isEqualTo(Duration.ofDays(1));
    task.run();
    verify(purge).purge();
  }
}
