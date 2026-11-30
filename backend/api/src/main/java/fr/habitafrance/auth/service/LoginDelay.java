package fr.habitafrance.auth.service;

/**
 * Atraso progressivo contra força bruta, contado por (IP + conta). Substitui o bloqueio de 15 min:
 * bloquear a CONTA deixava um terceiro travar a conta alheia de propósito; atrasar o par (IP,
 * conta) desacelera o atacante e o dono legítimo, vindo de outro IP, continua entrando.
 */
public interface LoginDelay {
  /** 429 com {@code Retry-After} se este (IP, conta) ainda está esperando; senão não faz nada. */
  void require(String ip, String account);

  /** Registra uma falha: a próxima espera dobra (1 s, 2 s, 4 s... até o teto). */
  void failure(String ip, String account);

  /** Entrada bem-sucedida: zera o contador do par. */
  void success(String ip, String account);

  /** Esquece tudo (uso em testes, como {@code RateLimiter.reset}). */
  void reset();
}
