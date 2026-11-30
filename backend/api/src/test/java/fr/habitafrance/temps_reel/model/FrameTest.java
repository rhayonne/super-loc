package fr.habitafrance.temps_reel.model;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class FrameTest {
  @Test
  void change_leva_id_e_so_tabela_op_id() {
    Frame f =
        new ChangeFrame(
            new EventId("e1", 3), new ClientEvent(Entite.NOTIFICATIONS, Operation.UPDATE, 9));
    assertThat(f.toWire())
        .isEqualTo(
            "id: e1.3\nevent: change\ndata: {\"table\":\"Notifications\",\"op\":\"UPDATE\",\"id\":9}\n\n");
    assertThat(f.terminal()).isFalse();
  }

  @Test
  void resync_nao_tem_id_para_nao_mover_o_cursor() {
    Frame f = new ResyncFrame(ResyncReason.OVERFLOW);
    assertThat(f.toWire()).isEqualTo("event: resync\ndata: {\"reason\":\"overflow\"}\n\n");
    assertThat(new ResyncFrame(ResyncReason.SOURCE_LOST).toWire()).contains("source_lost");
    assertThat(new ResyncFrame(ResyncReason.CURSOR_EXPIRED).toWire()).contains("cursor_expired");
    assertThat(f.terminal()).isFalse();
  }

  @Test
  void ready_diz_se_retomou_o_cursor_e_o_prazo() {
    assertThat(new ReadyFrame(Resume.RESUMED, 20, 1_800_000_000L).toWire())
        .isEqualTo(
            "retry: 3000\nevent: ready\ndata: {\"resumed\":true,\"heartbeat_seconds\":20,\"expires_at\":1800000000}\n\n");
    assertThat(new ReadyFrame(Resume.FRESH, 20, 5).toWire()).contains("\"resumed\":false");
    assertThat(new ReadyFrame(Resume.LOST, 20, 5).toWire()).contains("\"resumed\":false");
  }

  @Test
  void heartbeat_e_comentario_sse() {
    assertThat(new HeartbeatFrame().toWire()).isEqualTo(": hb\n\n");
  }

  @Test
  void bye_e_terminal_e_diz_por_que() {
    Frame f = new ByeFrame(CloseReason.TOKEN_EXPIRED);
    assertThat(f.terminal()).isTrue();
    assertThat(f.toWire()).isEqualTo("event: bye\ndata: {\"reason\":\"token_expired\"}\n\n");
    assertThat(new ByeFrame(CloseReason.SESSION_ENDED).toWire()).contains("session_ended");
    assertThat(new ByeFrame(CloseReason.SERVER_SHUTDOWN).toWire()).contains("server_shutdown");
  }
}
