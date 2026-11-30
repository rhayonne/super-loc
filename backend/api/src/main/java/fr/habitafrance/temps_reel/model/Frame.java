package fr.habitafrance.temps_reel.model;

/**
 * Um quadro do fluxo SSE. Cada tipo sabe se escrever (polimorfismo, sem {@code switch} de tipos).
 */
public sealed interface Frame
    permits ChangeFrame, ResyncFrame, ReadyFrame, HeartbeatFrame, ByeFrame {
  /** O texto exato que vai no fio (já com a linha em branco final). */
  String toWire();

  /** Depois de um quadro terminal o servidor fecha a conexão. */
  default boolean terminal() {
    return false;
  }
}
