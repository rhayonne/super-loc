package fr.habitafrance.temps_reel.repository;

/** Quem recebe o que a escuta do banco produz. Chamado pela thread da escuta: não pode bloquear. */
public interface SourceListener {
  /** Um payload cru de NOTIFY (ainda não validado). */
  void onPayload(String payload);

  /** A escuta caiu e foi restabelecida: eventos entre os dois momentos podem ter se perdido. */
  void onGap();
}
