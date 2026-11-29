package fr.habitafrance.auth.service;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;

import fr.habitafrance.auth.repository.AuditRepository;
import fr.habitafrance.auth.support.Fx;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class AuditTrailTest {
  @Test
  void grava_o_evento_e_nunca_propaga_falha_da_auditoria() {
    AuditRepository repo = mock(AuditRepository.class);
    AuditTrail trail = new AuditTrail(repo);
    trail.record("login_ok", Optional.empty(), Fx.CTX, Map.of());
    verify(repo).write("login_ok", Optional.empty(), Optional.empty(), Fx.CTX, Map.of());
    doThrow(new IllegalStateException("db fora"))
        .when(repo)
        .write(any(), any(), any(), any(), any());
    trail.record("login_ok", Optional.empty(), Fx.CTX, Map.of()); // não lança
  }
}
