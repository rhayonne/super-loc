package fr.habitafrance.shared.scheduling;

import java.time.Duration;

/**
 * Porta do agendador (E10): uma tarefa periódica do backend. Quem a implementa só declara NOME,
 * PERÍODO e o trabalho; quem agenda (a planificação, E10) coleta todos os beans desta interface.
 * Nesta etapa nada é agendado: não há {@code @Scheduled} nem {@code pg_cron}.
 */
public interface ScheduledTask {
  /** Identificador estável (logs/métricas): kebab-case, sem dado pessoal. */
  String name();

  /** Período sugerido entre duas execuções. */
  Duration every();

  /** Executa uma rodada. Deve ser idempotente e nunca registrar dado pessoal. */
  void run();
}
