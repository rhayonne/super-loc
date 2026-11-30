package fr.habitafrance.temps_reel.service;

/** O cliente fechou a conexão (a escrita falhou). Fluxo normal, não erro: sem stack trace. */
public class SinkClosedException extends RuntimeException {
  public SinkClosedException() {
    super("cliente desconectado", null, false, false);
  }
}
