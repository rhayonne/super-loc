package fr.habitafrance.auth.security;

import fr.habitafrance.auth.config.ProtectionProperties;
import fr.habitafrance.auth.service.AccountFailureCap;
import java.time.Clock;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Em memória (instância única, como o limitador de taxa e o atraso progressivo).
 *
 * <p>A chave é o TEXTO do e-mail normalizado, exista a conta ou não: o teto dispara igual para um
 * endereço inventado, então disparar (ou não) não revela nada sobre contas. Um registro por IP
 * (nunca por falha): a inundação de um IP não expulsa o registro dos outros. Janela por IP a partir
 * da sua primeira falha. Memória limitada: no teto de chaves descarta as esquecidas; se ainda
 * estiver cheio de ativas, o par novo passa sem registro (fail-open consciente). Reiniciar o
 * processo zera tudo.
 */
public class InMemoryAccountFailureCap implements AccountFailureCap {
  private static final int MAX_KEY = 320;

  /** Falhas de UM IP desde {@code inicioMs} (início da janela daquele IP). */
  private record Ip(long inicioMs, int falhas) {}

  private static final class Estado {
    final Map<String, Ip> porIp = new HashMap<>();
    boolean desafiada;
    long ultimaMs;
  }

  private final Clock clock;
  private final int teto;
  private final int minIps;
  private final long janelaMs;
  private final int maxChaves;
  private final ConcurrentHashMap<String, Estado> estados = new ConcurrentHashMap<>();

  public InMemoryAccountFailureCap(Clock clock, ProtectionProperties props, int maxChaves) {
    this.clock = clock;
    this.teto = props.failureCap();
    this.minIps = props.minDistinctIps();
    this.janelaMs = props.failureWindowSeconds() * 1000L;
    this.maxChaves = maxChaves;
  }

  @Override
  public boolean isChallenged(String account) {
    Estado e = estados.get(key(account));
    return e != null && e.desafiada;
  }

  @Override
  public boolean recordFailure(String account, String ip) {
    String chave = key(account);
    long agora = clock.millis();
    if (!estados.containsKey(chave) && estados.size() >= maxChaves) {
      limpa(agora);
      if (estados.size() >= maxChaves) {
        return false; // fail-open: preferível a derrubar o login de todos
      }
    }
    boolean[] disparou = {false};
    estados.compute(
        chave,
        (k, e) -> {
          Estado estado = e == null ? new Estado() : e;
          synchronized (estado) {
            estado.ultimaMs = agora;
            if (estado.desafiada) {
              return estado; // já em desafio: nada mais a contar (memória não cresce)
            }
            String origem = ip == null ? "unknown" : ip;
            estado.porIp.values().removeIf(r -> agora - r.inicioMs() > janelaMs);
            estado.porIp.merge(
                origem,
                new Ip(agora, 1),
                (antigo, novo) -> new Ip(antigo.inicioMs(), antigo.falhas() + 1));
            long total = estado.porIp.values().stream().mapToLong(Ip::falhas).sum();
            if (total >= teto && estado.porIp.size() >= minIps) {
              estado.desafiada = true;
              estado.porIp.clear();
              disparou[0] = true;
            }
          }
          return estado;
        });
    return disparou[0];
  }

  @Override
  public void clear(String account) {
    estados.remove(key(account));
  }

  @Override
  public void reset() {
    estados.clear();
  }

  /** Quantos IPs a conta tem registrados (só para testes de memória limitada). */
  int trackedEntries(String account) {
    Estado e = estados.get(key(account));
    return e == null ? 0 : e.porIp.size();
  }

  /** Esquece as contas sem falha na janela; uma conta EM DESAFIO nunca é esquecida. */
  private void limpa(long agora) {
    estados
        .entrySet()
        .removeIf(e -> !e.getValue().desafiada && agora - e.getValue().ultimaMs > janelaMs);
  }

  private static String key(String account) {
    String conta = account == null ? "" : account.strip().toLowerCase(Locale.ROOT);
    return conta.length() > MAX_KEY ? conta.substring(0, MAX_KEY) : conta;
  }
}
