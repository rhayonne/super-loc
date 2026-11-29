package fr.habitafrance.shared.ratelimit;

import java.time.Clock;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Janela fixa em memória (instância única no 1º corte). Memória LIMITADA: ao atingir o teto
 * descarta contadores expirados; se ainda estiver cheio de ativos, deixa passar a chave nova sem
 * registrá-la (fail-open consciente: preferível a derrubar o login de todo mundo num ataque com
 * muitos IPs).
 */
public class InMemoryRateLimiter implements RateLimiter {
  private record Janela(long inicioMs, int contagem, long duracaoMs) {}

  private final Clock clock;
  private final int teto;
  private final ConcurrentHashMap<String, Janela> janelas = new ConcurrentHashMap<>();

  public InMemoryRateLimiter(Clock clock, int teto) {
    this.clock = clock;
    this.teto = teto;
  }

  @Override
  public RateDecision tryAcquire(String bucket, String key, RateRule rule) {
    long agora = clock.millis();
    long duracao = rule.window().toMillis();
    String chave = bucket + '\u0000' + key;
    if (!janelas.containsKey(chave) && janelas.size() >= teto) {
      limpaExpirados(agora);
      if (janelas.size() >= teto) {
        return RateDecision.ok();
      }
    }
    RateDecision[] resultado = new RateDecision[1];
    janelas.compute(
        chave,
        (k, atual) -> {
          Janela j =
              (atual == null || agora - atual.inicioMs() >= duracao)
                  ? new Janela(agora, 0, duracao)
                  : atual;
          if (j.contagem() >= rule.max()) {
            long restanteMs = j.inicioMs() + duracao - agora;
            resultado[0] = new RateDecision(false, Math.max(1, (restanteMs + 999) / 1000));
            return j;
          }
          resultado[0] = RateDecision.ok();
          return new Janela(j.inicioMs(), j.contagem() + 1, duracao);
        });
    return resultado[0];
  }

  private void limpaExpirados(long agora) {
    janelas.entrySet().removeIf(e -> agora - e.getValue().inicioMs() >= e.getValue().duracaoMs());
  }

  @Override
  public void reset() {
    janelas.clear();
  }

  int size() {
    return janelas.size();
  }
}
