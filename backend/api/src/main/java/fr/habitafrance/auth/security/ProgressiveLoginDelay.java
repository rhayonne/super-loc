package fr.habitafrance.auth.security;

import fr.habitafrance.auth.service.LoginDelay;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.time.Clock;
import java.time.Duration;
import java.util.Locale;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Em memória (instância única, como o limitador de taxa). Memória LIMITADA: no teto descarta pares
 * esquecidos; se ainda estiver cheio de ativos deixa passar o par novo sem registrá-lo (fail-open
 * consciente). A chave NÃO depende de a conta existir (resposta idêntica: sem enumeração).
 */
public class ProgressiveLoginDelay implements LoginDelay {
  /** Sem falhas por este tempo, o histórico do par é esquecido. */
  private static final Duration ESQUECE = Duration.ofHours(1);

  private record Estado(int falhas, long ateMs, long ultimaMs) {}

  private final Clock clock;
  private final long baseMs;
  private final long tetoMs;
  private final int maxChaves;
  private final ConcurrentHashMap<String, Estado> estados = new ConcurrentHashMap<>();

  public ProgressiveLoginDelay(Clock clock, int baseSeconds, int maxSeconds, int maxChaves) {
    this.clock = clock;
    this.baseMs = baseSeconds * 1000L;
    this.tetoMs = maxSeconds * 1000L;
    this.maxChaves = maxChaves;
  }

  @Override
  public void require(String ip, String account) {
    Estado e = estados.get(key(ip, account));
    long agora = clock.millis();
    if (e != null && agora < e.ateMs()) {
      long segundos = (e.ateMs() - agora + 999) / 1000; // arredonda para cima
      throw new ApiException(ErrorCode.OVER_REQUEST_RATE_LIMIT, segundos);
    }
  }

  @Override
  public void failure(String ip, String account) {
    String chave = key(ip, account);
    long agora = clock.millis();
    if (!estados.containsKey(chave) && estados.size() >= maxChaves) {
      limpa(agora);
      if (estados.size() >= maxChaves) {
        return; // fail-open: preferível a derrubar o login de todos
      }
    }
    estados.compute(
        chave,
        (k, antigo) -> {
          int falhas =
              antigo == null || agora - antigo.ultimaMs() > ESQUECE.toMillis()
                  ? 1
                  : antigo.falhas() + 1;
          long espera = Math.min(tetoMs, baseMs << Math.min(falhas - 1, 30));
          return new Estado(falhas, agora + espera, agora);
        });
  }

  @Override
  public void success(String ip, String account) {
    estados.remove(key(ip, account));
  }

  @Override
  public void reset() {
    estados.clear();
  }

  private void limpa(long agora) {
    estados.entrySet().removeIf(e -> agora - e.getValue().ultimaMs() > ESQUECE.toMillis());
  }

  private static String key(String ip, String account) {
    String conta = account == null ? "" : account.strip().toLowerCase(Locale.ROOT);
    return (ip == null ? "unknown" : ip) + '\u0000' + conta;
  }
}
