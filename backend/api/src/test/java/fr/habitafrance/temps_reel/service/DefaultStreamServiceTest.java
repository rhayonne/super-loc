package fr.habitafrance.temps_reel.service;

import static fr.habitafrance.temps_reel.service.Fakes.event;
import static fr.habitafrance.temps_reel.service.Fakes.who;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.temps_reel.config.RealtimeProperties;
import fr.habitafrance.temps_reel.model.ByeFrame;
import fr.habitafrance.temps_reel.model.CloseReason;
import fr.habitafrance.temps_reel.model.Entite;
import fr.habitafrance.temps_reel.service.Fakes.FakeSessions;
import fr.habitafrance.temps_reel.service.Fakes.RecordingSink;
import java.time.Clock;
import java.time.Instant;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;

@Timeout(30)
class DefaultStreamServiceTest {
  private final RealtimeProperties props =
      new RealtimeProperties(2, 100, 1, 8, 100, 30, 100, 1000, 30);
  private final DefaultEventBus bus = new DefaultEventBus(100, () -> "ep");
  private final ConnectionRegistry registry =
      new ConnectionRegistry(props.maxPerUser(), props.maxTotal());
  private final FakeSessions sessions = new FakeSessions();
  private final DefaultStreamService service =
      new DefaultStreamService(bus, registry, sessions, Clock.systemUTC(), props);
  private final UUID user = UUID.randomUUID();
  private final UUID session = UUID.randomUUID();

  private static void until(java.util.function.BooleanSupplier c) throws InterruptedException {
    long limit = System.nanoTime() + TimeUnit.SECONDS.toNanos(10);
    while (!c.getAsBoolean() && System.nanoTime() < limit) {
      Thread.sleep(5);
    }
    assertThat(c.getAsBoolean()).as("condicao esperada").isTrue();
  }

  @Test
  void token_sem_prazo_ou_vencido_e_401_e_nao_toma_vaga() {
    assertThatThrownBy(
            () -> service.stream(who(user, session, null), Optional.empty(), new RecordingSink()))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(401);
              assertThat(e.code()).isEqualTo(ErrorCode.BAD_JWT);
            });
    assertThatThrownBy(
            () ->
                service.stream(
                    who(user, session, Instant.now().minusSeconds(1)),
                    Optional.empty(),
                    new RecordingSink()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(401));
    assertThat(registry.size()).isZero();
    assertThat(sessions.batches).as("nem chegou a consultar o banco").isEmpty();
  }

  @Test
  void sessao_invalida_ou_limitada_e_401() {
    sessions.valid = r -> false;
    RecordingSink sink = new RecordingSink();
    assertThatThrownBy(
            () ->
                service.stream(
                    who(user, session, Instant.now().plusSeconds(60)), Optional.empty(), sink))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(401);
              assertThat(e.code()).isEqualTo(ErrorCode.SESSION_NOT_FOUND);
            });
    assertThat(sink.frames).as("nada foi escrito").isEmpty();
    assertThat(registry.size()).isZero();
  }

  @Test
  void banco_fora_e_503_retentavel() {
    sessions.failure = new IllegalStateException("db");
    assertThatThrownBy(
            () ->
                service.stream(
                    who(user, session, Instant.now().plusSeconds(60)),
                    Optional.empty(),
                    new RecordingSink()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(503));
    assertThat(registry.size()).isZero();
  }

  @Test
  void entrega_so_o_que_e_do_usuario_e_libera_tudo_ao_terminar() throws Exception {
    RecordingSink sink = new RecordingSink();
    Thread t =
        Thread.ofVirtual()
            .start(
                () ->
                    service.stream(
                        who(user, session, Instant.now().plusSeconds(60)), Optional.empty(), sink));
    until(() -> bus.subscribers() == 1);
    bus.publish(event(Entite.MESSAGES, 1, user));
    bus.publish(event(Entite.MESSAGES, 2, UUID.randomUUID())); // de OUTRO
    bus.publish(event(Entite.NOTIFICATIONS, 3, user, UUID.randomUUID()));
    until(() -> sink.frames.size() >= 3);
    assertThat(sink.wires()).anyMatch(w -> w.startsWith("retry: 3000\nevent: ready"));
    assertThat(sink.wires().stream().filter(w -> w.contains("event: change"))).hasSize(2);
    assertThat(String.join("", sink.wires())).doesNotContain("\"id\":2");
    registry.closeAll(CloseReason.SERVER_SHUTDOWN);
    t.join();
    assertThat(sink.frames.getLast()).isEqualTo(new ByeFrame(CloseReason.SERVER_SHUTDOWN));
    assertThat(registry.size()).isZero();
    assertThat(bus.subscribers()).isZero();
  }

  @Test
  void retoma_pelo_last_event_id() throws Exception {
    bus.publish(event(Entite.MESSAGES, 1, user));
    bus.publish(event(Entite.MESSAGES, 2, user));
    bus.publish(event(Entite.MESSAGES, 3, UUID.randomUUID()));
    RecordingSink sink = new RecordingSink();
    Thread t =
        Thread.ofVirtual()
            .start(
                () ->
                    service.stream(
                        who(user, session, Instant.now().plusSeconds(60)),
                        Optional.of("ep.1"),
                        sink));
    until(() -> sink.frames.size() >= 2);
    registry.closeAll(CloseReason.SERVER_SHUTDOWN);
    t.join();
    assertThat(sink.wires().get(0)).contains("\"resumed\":true");
    assertThat(sink.wires().get(1)).startsWith("id: ep.2\n");
  }

  @Test
  void last_event_id_lixo_vira_conexao_nova() throws Exception {
    RecordingSink sink = new RecordingSink();
    Thread t =
        Thread.ofVirtual()
            .start(
                () ->
                    service.stream(
                        who(user, session, Instant.now().plusSeconds(60)),
                        Optional.of("lixo!!"),
                        sink));
    until(() -> !sink.frames.isEmpty());
    registry.closeAll(CloseReason.SERVER_SHUTDOWN);
    t.join();
    assertThat(sink.wires().get(0)).contains("\"resumed\":false");
  }

  @Test
  void limite_por_usuario_e_a_vaga_volta_quando_o_cliente_cai() throws Exception {
    RecordingSink s1 = new RecordingSink();
    RecordingSink s2 = new RecordingSink();
    Instant exp = Instant.now().plusSeconds(60);
    Thread t1 =
        Thread.ofVirtual()
            .start(() -> service.stream(who(user, session, exp), Optional.empty(), s1));
    Thread t2 =
        Thread.ofVirtual()
            .start(() -> service.stream(who(user, session, exp), Optional.empty(), s2));
    until(() -> registry.size() == 2);
    assertThatThrownBy(
            () -> service.stream(who(user, session, exp), Optional.empty(), new RecordingSink()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
    s1.failAfter = 0; // o cliente 1 "cai": o proximo heartbeat falha e libera a vaga
    t1.join();
    until(() -> registry.size() == 1);
    RecordingSink s3 = new RecordingSink();
    Thread t3 =
        Thread.ofVirtual()
            .start(() -> service.stream(who(user, session, exp), Optional.empty(), s3));
    until(() -> registry.size() == 2);
    registry.closeAll(CloseReason.SERVER_SHUTDOWN);
    t2.join();
    t3.join();
    assertThat(registry.size()).isZero();
  }

  @Test
  void erro_do_destino_nao_vaza_vaga_nem_assinatura() throws Exception {
    RecordingSink sink = new RecordingSink();
    sink.failAfter = 0; // falha ja no ready
    service.stream(who(user, session, Instant.now().plusSeconds(60)), Optional.empty(), sink);
    assertThat(registry.size()).isZero();
    assertThat(bus.subscribers()).isZero();
  }
}
