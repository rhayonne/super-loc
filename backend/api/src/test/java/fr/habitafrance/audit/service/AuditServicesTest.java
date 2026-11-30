package fr.habitafrance.audit.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.audit.model.SignerRole;
import fr.habitafrance.audit.repository.ConnectionLogRepository;
import fr.habitafrance.audit.repository.SignatureAuditRepository;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.edl.model.EdlContext;
import fr.habitafrance.edl.service.EdlAccess;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import fr.habitafrance.shared.ratelimit.Throttle;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.support.Edls;
import fr.habitafrance.support.Pessoas;
import java.time.Clock;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class AuditServicesTest {
  @Mock CallerResolver callers;
  @Mock EdlAccess edls;
  @Mock SignatureAuditRepository audit;
  @Mock ConnectionLogRepository logs;

  private final ClientContext ctx = new ClientContext("203.0.113.9", "JUnit/1");
  private final AuthenticatedPrincipal who =
      new AuthenticatedPrincipal(UUID.randomUUID(), UUID.randomUUID());
  private final SignerRoleResolver roles = new SignerRoleResolver();

  private DefaultSignatureAuditService service() {
    return new DefaultSignatureAuditService(callers, edls, roles, audit);
  }

  @Test
  void locataire_assina_e_o_papel_vem_do_edl_nao_do_cliente() {
    Appelant loc = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    EdlContext e = Edls.base(Pessoas.novoId(), Optional.of(loc.id()));
    when(callers.resolve(who)).thenReturn(loc);
    when(edls.visibleContext(loc.id(), 42)).thenReturn(e);
    String hash = service().record(who, 42, "edl", SignerRole.LOCATAIRE, ctx);
    assertThat(hash).hasSize(64);
    verify(audit)
        .write(
            42, "edl", SignerRole.LOCATAIRE, loc.id(), loc.email(), hash, "203.0.113.9", "JUnit/1");
  }

  @Test
  void locataire_declarando_proprietaire_e_recusado_e_nada_e_gravado() {
    Appelant loc = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    when(callers.resolve(who)).thenReturn(loc);
    when(edls.visibleContext(loc.id(), 42))
        .thenReturn(Edls.base(Pessoas.novoId(), Optional.of(loc.id())));
    assertThatThrownBy(() -> service().record(who, 42, "edl", SignerRole.PROPRIETAIRE, ctx))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(403);
              assertThat(e.getMessage()).isEqualTo("Rôle incohérent avec cet état des lieux.");
            });
    verify(audit, never()).write(anyLong(), any(), any(), any(), any(), any(), any(), any());
  }

  @Test
  void quem_ve_o_edl_mas_nao_assina_e_recusado() {
    Appelant sa = Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null);
    when(callers.resolve(who)).thenReturn(sa);
    when(edls.visibleContext(sa.id(), 42))
        .thenReturn(Edls.base(Pessoas.novoId(), Optional.of(Pessoas.novoId())));
    when(edls.isPreneur(42, sa.id())).thenReturn(false);
    assertThatThrownBy(() -> service().record(who, 42, "bail", SignerRole.PROPRIETAIRE, ctx))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.getMessage()).contains("pas signataire"));
  }

  @Test
  void edl_alheio_vindo_da_rls_propaga_403_sem_gravar() {
    Appelant loc = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    when(callers.resolve(who)).thenReturn(loc);
    when(edls.visibleContext(loc.id(), 42)).thenThrow(new ApiException(ErrorCode.FORBIDDEN));
    assertThatThrownBy(() -> service().record(who, 42, "edl", SignerRole.LOCATAIRE, ctx))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    verify(audit, never()).write(anyLong(), any(), any(), any(), any(), any(), any(), any());
  }

  @Test
  void resolucao_do_papel() {
    UserId_ prop = new UserId_();
    Appelant doProp = new Appelant(prop.id, "p@x.fr", Optional.empty());
    EdlContext e = Edls.base(prop.id, Optional.empty());
    assertThat(roles.resolve(doProp, e, false)).contains(SignerRole.PROPRIETAIRE);
    // preneur de um EDL commune
    Appelant preneur = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    assertThat(roles.resolve(preneur, e, true)).contains(SignerRole.LOCATAIRE);
    // membro da entreprise bailleresse
    EdlContext comEntreprise =
        new EdlContext(
            e.id(),
            e.typeEdl(),
            e.partie(),
            e.typeBail(),
            e.proprietaireId(),
            e.locataireId(),
            OptionalLong.of(9),
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            false,
            false,
            "",
            "",
            "",
            "",
            java.util.List.of(),
            0);
    Appelant membro = Pessoas.appelant(TypeCompte.ADMIN_GROUPE, true, 9L);
    assertThat(roles.resolve(membro, comEntreprise, false)).contains(SignerRole.PROPRIETAIRE);
    Appelant outraEntreprise = Pessoas.appelant(TypeCompte.ADMIN_GROUPE, true, 10L);
    assertThat(roles.resolve(outraEntreprise, comEntreprise, false)).isEmpty();
    Appelant semEntreprise = Pessoas.appelant(TypeCompte.ADMIN_GROUPE, true, null);
    assertThat(roles.resolve(semEntreprise, comEntreprise, false)).isEmpty();
    assertThat(roles.resolve(Pessoas.semPerfil(), comEntreprise, false)).isEmpty();
    assertThat(roles.resolve(membro, e, false)).isEmpty();
  }

  private static final class UserId_ {
    final fr.habitafrance.auth.model.UserId id = Pessoas.novoId();
  }

  private DefaultConnectionLogService logService(int porMinuto) {
    RateLimitProperties props = new RateLimitProperties(30, 150, 30, 1000, porMinuto, 10);
    return new DefaultConnectionLogService(
        callers, logs, new Throttle(new InMemoryRateLimiter(Clock.systemUTC(), 1000)), props);
  }

  @Test
  void log_connection_grava_aparelho_navegador_e_limita_o_fuso() {
    Appelant a = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    when(callers.resolve(who)).thenReturn(a);
    logService(5)
        .record(
            who,
            Optional.of(" Europe/Paris" + "x".repeat(100)),
            new ClientContext("203.0.113.9", "Mozilla/5.0 (iPhone) Safari/604"));
    verify(logs)
        .write(
            eq(a.id()),
            eq(a.email()),
            eq("203.0.113.9"),
            eq("Mozilla/5.0 (iPhone) Safari/604"),
            eq("iPhone"),
            eq("Safari"),
            eq(("Europe/Paris" + "x".repeat(100)).substring(0, 64)));
  }

  @Test
  void log_connection_sem_ip_nem_ua_nem_fuso() {
    Appelant a = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    when(callers.resolve(who)).thenReturn(a);
    logService(5).record(who, Optional.of("  "), new ClientContext(null, null));
    verify(logs).write(a.id(), a.email(), "unknown", "", "Inconnu", "Inconnu", null);
  }

  @Test
  void log_connection_tem_limite_por_usuario() {
    Appelant a = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    when(callers.resolve(who)).thenReturn(a);
    DefaultConnectionLogService s = logService(2);
    s.record(who, Optional.empty(), ctx);
    s.record(who, Optional.empty(), ctx);
    assertThatThrownBy(() -> s.record(who, Optional.empty(), ctx))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
  }
}
