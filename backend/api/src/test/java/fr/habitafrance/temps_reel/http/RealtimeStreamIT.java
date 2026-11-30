package fr.habitafrance.temps_reel.http;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.security.JwtAccessTokenService;
import fr.habitafrance.auth.service.AccessTokenIssuer;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.support.World;
import fr.habitafrance.support.World.Actor;
import fr.habitafrance.temps_reel.service.ConnectionRegistry;
import fr.habitafrance.temps_reel.service.DefaultEventBus;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Duration;
import java.util.UUID;
import java.util.regex.Pattern;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;

/**
 * O fluxo SSE de ponta a ponta: servidor REAL (porta aleatória), Postgres REAL (gatilhos + LISTEN)
 * e HttpClient lendo em fluxo. Adversos: o usuário A jamais vê o evento de B, nada de conteúdo no
 * fio, sessão limitada/vencida/revogada, tetos de conexão, cliente lento, inundação, queda do
 * LISTEN.
 */
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = {
      "api.realtime.max-per-user=2",
      "api.realtime.max-total=5",
      "api.realtime.heartbeat-seconds=1",
      "api.realtime.revalidate-seconds=1",
      "api.realtime.queue-capacity=16",
      "api.realtime.reconnect-min-millis=100",
      "api.realtime.reconnect-max-millis=500"
    })
@ActiveProfiles("test")
@Timeout(60)
class RealtimeStreamIT {
  private static final Duration WAIT = Duration.ofSeconds(8);
  private static final Duration QUIET = Duration.ofMillis(1500);

  @Value("${local.server.port}")
  int port;

  @Autowired AccessTokenIssuer issuer;
  @Autowired RateLimiter limiter;
  @Autowired ConnectionRegistry registry;
  @Autowired DefaultEventBus bus;
  World world;

  @BeforeEach
  void abre() {
    world = new World(issuer);
    limiter.reset();
  }

  @AfterEach
  void fecha() throws Exception {
    long limit = System.nanoTime() + Duration.ofSeconds(10).toNanos();
    while (registry.size() > 0 && System.nanoTime() < limit) {
      Thread.sleep(20); // os streams do teste terminam sozinhos (bye/fechamento do cliente)
    }
    world.close();
  }

  private Actor user() {
    return world.actor("locataire", null);
  }

  /** Locataire A e proprietário B de um imóvel, com uma demanda entre os dois. */
  private record Cena(Actor locataire, Actor proprietaire, long demande) {}

  private Cena cena() {
    Actor loc = user();
    Actor owner = world.actor("proprietaire", null);
    long imm = world.immeuble(owner.id(), "Imm E9a");
    return new Cena(loc, owner, world.demande(loc.id(), imm));
  }

  // ------------------------------------------------------------------ admissão (401 / 429)

  @Test
  void sem_token_ou_token_ruim_e_401_com_corpo_json() throws Exception {
    for (String bearer : new String[] {null, "lixo", "a.b.c"}) {
      try (SseClient c = SseClient.open(port, bearer, null)) {
        assertThat(c.status).as("bearer=%s", bearer).isEqualTo(401);
        assertThat(c.contentType).startsWith("application/problem+json");
        assertThat(c.errorBody()).contains("bad_jwt");
      }
    }
  }

  @Test
  void token_assinado_com_outra_chave_e_401() throws Exception {
    Actor a = user();
    JwtAccessTokenService outro =
        new JwtAccessTokenService(
            "outra-chave-de-teste-com-mais-de-trinta-e-dois-bytes!!", 900, Clock.systemUTC());
    UUID sid = world.newSessionId(a.id(), "password");
    String token =
        outro.issue(new UserId(a.id()), new SessionId(sid), Email.of(a.email())).token().value();
    try (SseClient c = SseClient.open(port, token, null)) {
      assertThat(c.status).isEqualTo(401);
    }
  }

  @Test
  void sessao_limitada_do_link_de_confirmacao_e_recusada() throws Exception {
    Actor a = user();
    String limitado = world.newToken(a.id(), a.email(), "confirmation");
    try (SseClient c = SseClient.open(port, limitado, null)) {
      assertThat(c.status).isEqualTo(401);
      assertThat(c.errorBody()).contains("session_not_found");
    }
  }

  @Test
  void sessao_revogada_e_usuario_banido_nao_abrem() throws Exception {
    Actor a = user();
    world
        .admin()
        .sql("select app_auth.revoke_sessions(:u, null, 'global', 'teste')")
        .param("u", a.id())
        .query()
        .listOfRows();
    try (SseClient c = SseClient.open(port, a.token(), null)) {
      assertThat(c.status).isEqualTo(401);
    }
    Actor b = user();
    world
        .admin()
        .sql("update app_auth.users set banned_until = now() + interval '1 day' where id = :u")
        .param("u", b.id())
        .update();
    try (SseClient c = SseClient.open(port, b.token(), null)) {
      assertThat(c.status).isEqualTo(401);
    }
  }

  @Test
  void token_ja_vencido_e_401_mesmo_dentro_da_tolerancia_de_relogio() throws Exception {
    Actor a = user();
    // emitido há 902 s com vida de 900 s: venceu há 2 s, DENTRO dos 5 s de tolerância do
    // verificador JWT
    Clock passado = Clock.offset(Clock.systemUTC(), Duration.ofSeconds(-902));
    JwtAccessTokenService velho =
        new JwtAccessTokenService(System.getenv("AUTH_JWT_SECRET"), 900, passado);
    UUID sid = world.newSessionId(a.id(), "password");
    String token =
        velho.issue(new UserId(a.id()), new SessionId(sid), Email.of(a.email())).token().value();
    try (SseClient c = SseClient.open(port, token, null)) {
      assertThat(c.status).isEqualTo(401);
      assertThat(c.errorBody()).contains("bad_jwt");
    }
  }

  @Test
  void token_na_url_nao_vale() throws Exception {
    Actor a = user();
    var req =
        java.net.http.HttpRequest.newBuilder(
                java.net.URI.create(
                    "http://127.0.0.1:" + port + "/realtime/v1/stream?access_token=" + a.token()))
            .GET()
            .build();
    var res =
        java.net.http.HttpClient.newHttpClient()
            .send(req, java.net.http.HttpResponse.BodyHandlers.ofString());
    assertThat(res.statusCode()).isEqualTo(401);
  }

  @Test
  void preflight_cors_aceita_last_event_id_e_so_a_origem_permitida() throws Exception {
    var http = java.net.http.HttpClient.newHttpClient();
    java.util.function.Function<String, java.net.http.HttpRequest> pre =
        origin ->
            java.net.http.HttpRequest.newBuilder(
                    java.net.URI.create("http://127.0.0.1:" + port + "/realtime/v1/stream"))
                .method("OPTIONS", java.net.http.HttpRequest.BodyPublishers.noBody())
                .header("Origin", origin)
                .header("Access-Control-Request-Method", "GET")
                .header("Access-Control-Request-Headers", "authorization,last-event-id")
                .build();
    var ok =
        http.send(
            pre.apply("http://localhost:44785"),
            java.net.http.HttpResponse.BodyHandlers.ofString());
    assertThat(ok.statusCode()).isEqualTo(200);
    assertThat(ok.headers().firstValue("access-control-allow-headers").orElse(""))
        .contains("last-event-id")
        .contains("authorization");
    assertThat(ok.headers().allValues("access-control-allow-origin"))
        .containsExactly("http://localhost:44785");
    var ruim =
        http.send(
            pre.apply("https://evil.example"), java.net.http.HttpResponse.BodyHandlers.ofString());
    assertThat(ruim.statusCode()).isEqualTo(403);
  }

  @Test
  void metodo_errado_nao_abre_stream() throws Exception {
    Actor a = user();
    var req =
        java.net.http.HttpRequest.newBuilder(
                java.net.URI.create("http://127.0.0.1:" + port + "/realtime/v1/stream"))
            .header("Authorization", "Bearer " + a.token())
            .POST(java.net.http.HttpRequest.BodyPublishers.noBody())
            .build();
    var res =
        java.net.http.HttpClient.newHttpClient()
            .send(req, java.net.http.HttpResponse.BodyHandlers.ofString());
    assertThat(res.statusCode()).isEqualTo(405);
  }

  @Test
  void tetos_por_usuario_e_total_respondem_429_com_corpo_json() throws Exception {
    Actor a = user();
    Actor b = user();
    Actor c = user();
    Actor d = user();
    try (SseClient a1 = SseClient.open(port, a.token(), null);
        SseClient a2 = SseClient.open(port, a.token(), null);
        SseClient a3 = SseClient.open(port, a.token(), null);
        SseClient b1 = SseClient.open(port, b.token(), null);
        SseClient b2 = SseClient.open(port, b.token(), null);
        SseClient c1 = SseClient.open(port, c.token(), null);
        SseClient d1 = SseClient.open(port, d.token(), null)) {
      assertThat(a1.status).isEqualTo(200);
      assertThat(a2.status).isEqualTo(200);
      assertThat(a3.status).as("3a conexao do mesmo usuario").isEqualTo(429);
      assertThat(a3.contentType).startsWith("application/problem+json");
      assertThat(a3.errorBody()).contains("too_many_streams");
      assertThat(b1.status).isEqualTo(200);
      assertThat(b2.status).isEqualTo(200);
      assertThat(c1.status).as("5a conexao (ultima vaga)").isEqualTo(200);
      assertThat(d1.status).as("6a conexao no total (teto 5)").isEqualTo(429);
      assertThat(d1.errorBody()).contains("too_many_streams");
    }
  }

  // ------------------------------------------------------------------ entrega e isolamento

  @Test
  void entrega_ao_destinatario_certo_e_a_ninguem_mais_sem_conteudo_no_fio() throws Exception {
    Cena x = cena();
    Actor intruso = user();
    try (SseClient loc = SseClient.open(port, x.locataire().token(), null);
        SseClient owner = SseClient.open(port, x.proprietaire().token(), null);
        SseClient out = SseClient.open(port, intruso.token(), null)) {
      assertThat(loc.awaitEvent("ready", WAIT)).isPresent();
      assertThat(owner.awaitEvent("ready", WAIT)).isPresent();
      assertThat(out.awaitEvent("ready", WAIT)).isPresent();
      assertThat(loc.contentType).startsWith("text/event-stream");

      long msg =
          world.message(
              x.demande(), x.locataire().id(), x.proprietaire().id(), "SEGREDO-CORPO-E9A");

      String frame =
          owner
              .await(f -> f.contains("\"table\":\"Messages\"") && f.contains("\"id\":" + msg), WAIT)
              .orElseThrow();
      assertThat(frame)
          .contains("event: change")
          .contains("\"op\":\"INSERT\"")
          .matches(Pattern.compile("(?s)id: [0-9a-z]+\\.\\d+\\n.*"));
      assertThat(loc.await(f -> f.contains("\"id\":" + msg), WAIT))
          .as("o remetente tambem recebe")
          .isPresent();
      // quem NAO e parte da conversa nao recebe nada, e nada no fio carrega
      // conteudo/identificadores
      Thread.sleep(QUIET.toMillis());
      assertThat(out.changes()).as("intruso").isEmpty();
      String tudo =
          String.join("\n", owner.frames)
              + String.join("\n", loc.frames)
              + String.join("\n", out.frames);
      assertThat(tudo)
          .doesNotContain("SEGREDO")
          .doesNotContain(x.locataire().id().toString())
          .doesNotContain(x.proprietaire().id().toString())
          .doesNotContain(x.locataire().email())
          .doesNotContain("Imm E9a");
    }
  }

  @Test
  void notificacao_vai_so_ao_destinatario_e_demande_ao_locataire_e_ao_dono() throws Exception {
    Actor dest = user();
    Actor outro = user();
    Cena x = cena();
    try (SseClient d = SseClient.open(port, dest.token(), null);
        SseClient o = SseClient.open(port, outro.token(), null);
        SseClient owner = SseClient.open(port, x.proprietaire().token(), null)) {
      d.awaitEvent("ready", WAIT);
      o.awaitEvent("ready", WAIT);
      owner.awaitEvent("ready", WAIT);
      long n = world.notification(dest.id(), outro.id(), "TITULO-SECRETO");
      assertThat(
              d.await(
                  f -> f.contains("\"table\":\"Notifications\"") && f.contains("\"id\":" + n),
                  WAIT))
          .isPresent();
      // dono do imovel: ve a demanda criada DEPOIS da conexao
      Actor loc2 = user();
      long imm =
          world
              .admin()
              .sql("select id from public.\"Immeubles\" where owner_id = :o limit 1")
              .param("o", x.proprietaire().id())
              .query(Long.class)
              .single();
      long dem = world.demande(loc2.id(), imm);
      assertThat(
              owner.await(
                  f -> f.contains("\"table\":\"Demandes_Contact\"") && f.contains("\"id\":" + dem),
                  WAIT))
          .isPresent();
      Thread.sleep(QUIET.toMillis());
      assertThat(o.changes().stream().filter(f -> f.contains("Notifications")))
          .as("o remetente da notificacao nao e destinatario")
          .isEmpty();
      assertThat(String.join("", d.frames)).doesNotContain("TITULO-SECRETO");
    }
  }

  @Test
  void last_event_id_repete_o_que_faltou_sem_vazar_o_dos_outros() throws Exception {
    Cena x = cena();
    Actor outro = user();
    long m1;
    String cursor;
    try (SseClient owner = SseClient.open(port, x.proprietaire().token(), null)) {
      owner.awaitEvent("ready", WAIT);
      m1 = world.message(x.demande(), x.locataire().id(), x.proprietaire().id(), "um");
      String f = owner.await(x2 -> x2.contains("\"id\":" + m1), WAIT).orElseThrow();
      cursor =
          Pattern.compile("id: (\\S+)").matcher(f).results().findFirst().orElseThrow().group(1);
    }
    // o cliente caiu; acontecem dois eventos: um dele, um de OUTRA conversa
    long m2 = world.message(x.demande(), x.locataire().id(), x.proprietaire().id(), "dois");
    Cena y = cena();
    long m3 = world.message(y.demande(), y.locataire().id(), y.proprietaire().id(), "tres");
    try (SseClient owner = SseClient.open(port, x.proprietaire().token(), cursor)) {
      assertThat(owner.awaitEvent("ready", WAIT).orElseThrow()).contains("\"resumed\":true");
      assertThat(owner.await(f -> f.contains("\"id\":" + m2), WAIT)).isPresent();
      Thread.sleep(QUIET.toMillis());
      assertThat(owner.frames.stream().anyMatch(f -> f.contains("\"id\":" + m1)))
          .as("nao repete o que ja viu")
          .isFalse();
      assertThat(owner.frames.stream().anyMatch(f -> f.contains("\"id\":" + m3)))
          .as("nao recebe a conversa de outro")
          .isFalse();
    }
    try (SseClient fresh = SseClient.open(port, outro.token(), cursor)) {
      assertThat(fresh.awaitEvent("ready", WAIT).orElseThrow()).contains("\"resumed\":true");
      Thread.sleep(500);
      assertThat(fresh.changes()).as("replay e filtrado pela audiencia").isEmpty();
    }
    try (SseClient lixo = SseClient.open(port, x.proprietaire().token(), "zz9.5")) {
      assertThat(lixo.awaitEvent("resync", WAIT).orElseThrow()).contains("cursor_expired");
    }
  }

  // ------------------------------------------------------------------ vida da conexão

  @Test
  void token_que_vence_fecha_o_stream_com_bye() throws Exception {
    Actor a = user();
    JwtAccessTokenService curto =
        new JwtAccessTokenService(System.getenv("AUTH_JWT_SECRET"), 3, Clock.systemUTC());
    UUID sid = world.newSessionId(a.id(), "password");
    String token =
        curto.issue(new UserId(a.id()), new SessionId(sid), Email.of(a.email())).token().value();
    try (SseClient c = SseClient.open(port, token, null)) {
      assertThat(c.status).isEqualTo(200);
      assertThat(c.awaitEnd(Duration.ofSeconds(10))).as("o servidor encerra no exp").isTrue();
      assertThat(c.frames.getLast()).contains("event: bye").contains("token_expired");
    }
  }

  @Test
  void logout_e_ban_derrubam_o_stream_em_poucos_segundos() throws Exception {
    Actor a = user();
    Actor b = user();
    try (SseClient ca = SseClient.open(port, a.token(), null);
        SseClient cb = SseClient.open(port, b.token(), null)) {
      ca.awaitEvent("ready", WAIT);
      cb.awaitEvent("ready", WAIT);
      world
          .admin()
          .sql("select app_auth.revoke_sessions(:u, null, 'global', 'logout')")
          .param("u", a.id())
          .query()
          .listOfRows();
      world
          .admin()
          .sql("update app_auth.users set banned_until = now() + interval '1 day' where id = :u")
          .param("u", b.id())
          .update();
      assertThat(ca.awaitEnd(Duration.ofSeconds(8))).isTrue();
      assertThat(cb.awaitEnd(Duration.ofSeconds(8))).isTrue();
      assertThat(ca.frames.getLast()).contains("session_ended");
      assertThat(cb.frames.getLast()).contains("session_ended");
    }
  }

  @Test
  void ocioso_recebe_heartbeat() throws Exception {
    Actor a = user();
    try (SseClient c = SseClient.open(port, a.token(), null)) {
      assertThat(c.await(f -> f.startsWith(": hb"), Duration.ofSeconds(5))).isPresent();
    }
  }

  @Test
  void vaga_volta_quando_o_cliente_fecha() throws Exception {
    Actor a = user();
    SseClient a1 = SseClient.open(port, a.token(), null);
    SseClient a2 = SseClient.open(port, a.token(), null);
    a1.awaitEvent("ready", WAIT);
    a2.awaitEvent("ready", WAIT);
    a1.close();
    a2.close();
    long limit = System.nanoTime() + Duration.ofSeconds(10).toNanos();
    while (registry.size() > 0 && System.nanoTime() < limit) {
      Thread.sleep(50); // o heartbeat de 1 s revela o fechamento
    }
    assertThat(registry.size()).isZero();
    try (SseClient again = SseClient.open(port, a.token(), null)) {
      assertThat(again.status).isEqualTo(200);
    }
  }

  // ------------------------------------------------------------------ carga e falhas

  @Test
  void inundacao_nao_derruba_o_stream_e_o_cliente_continua_servido() throws Exception {
    Cena x = cena();
    try (SseClient owner = SseClient.open(port, x.proprietaire().token(), null)) {
      owner.awaitEvent("ready", WAIT);
      world
          .admin()
          .sql(
              "insert into public.\"Notifications\" (proprietaire_id, recipient_id, type, title) "
                  + "select :s, :r, 'x', 'flood' from generate_series(1, 3000)")
          .param("s", x.locataire().id())
          .param("r", x.proprietaire().id())
          .update();
      long marcador = world.notification(x.proprietaire().id(), x.locataire().id(), "fim");
      // ou entrega o marcador, ou avisou resync: nunca silencio, e a conexao segue viva
      assertThat(
              owner.await(
                  f -> f.contains("\"id\":" + marcador) || f.contains("event: resync"), WAIT))
          .isPresent();
      long m2 = world.notification(x.proprietaire().id(), x.locataire().id(), "depois");
      assertThat(owner.await(f -> f.contains("\"id\":" + m2), WAIT))
          .as("segue vivo depois da inundacao")
          .isPresent();
      assertThat(owner.ended()).isFalse();
    }
  }

  @Test
  void cliente_que_nao_le_nao_atrapalha_os_outros() throws Exception {
    Cena x = cena();
    try (Socket mudo = new Socket("127.0.0.1", port);
        SseClient bom = SseClient.open(port, x.proprietaire().token(), null)) {
      mudo.getOutputStream()
          .write(
              ("GET /realtime/v1/stream HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer "
                      + x.proprietaire().token()
                      + "\r\n\r\n")
                  .getBytes(StandardCharsets.US_ASCII));
      mudo.getOutputStream().flush(); // ... e nunca mais le a resposta
      bom.awaitEvent("ready", WAIT);
      long t0 = System.nanoTime();
      long ultimo = 0;
      for (int i = 0; i < 300; i++) {
        ultimo = world.notification(x.proprietaire().id(), x.locataire().id(), "m" + i);
      }
      long alvo = ultimo;
      assertThat(bom.await(f -> f.contains("\"id\":" + alvo) || f.contains("event: resync"), WAIT))
          .isPresent();
      assertThat(Duration.ofNanos(System.nanoTime() - t0)).isLessThan(Duration.ofSeconds(20));
    }
  }

  @Test
  void queda_do_listen_reconecta_e_manda_resync_a_todos() throws Exception {
    Cena x = cena();
    try (SseClient owner = SseClient.open(port, x.proprietaire().token(), null)) {
      owner.awaitEvent("ready", WAIT);
      int n =
          world
              .admin()
              .sql(
                  "select count(pg_terminate_backend(pid)) from pg_stat_activity where application_name = 'habitafrance-realtime'")
              .query(Integer.class)
              .single();
      assertThat(n).isGreaterThanOrEqualTo(1);
      assertThat(owner.awaitEvent("resync", Duration.ofSeconds(15)).orElseThrow())
          .contains("source_lost");
      long m =
          world.message(x.demande(), x.locataire().id(), x.proprietaire().id(), "depois da queda");
      assertThat(owner.await(f -> f.contains("\"id\":" + m), WAIT))
          .as("a escuta voltou")
          .isPresent();
      assertThat(bus.epoch()).isNotBlank();
    }
  }
}
