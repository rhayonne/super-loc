package fr.habitafrance.shared.error;

import java.util.Map;
import java.util.OptionalLong;

/**
 * Erro de negócio com código estável. A mensagem é SEMPRE fixa/segura: nunca dado pessoal, nunca o
 * texto de uma exceção interna.
 */
public class ApiException extends RuntimeException {
  private final ErrorCode code;
  private final int status;
  private final Map<String, Object> extras;
  private final long retryAfterSeconds;

  public ApiException(ErrorCode code) {
    this(code, code.defaultMessage(), code.status(), Map.of(), 0);
  }

  public ApiException(ErrorCode code, String message) {
    this(code, message, code.status(), Map.of(), 0);
  }

  /** Mensagem fixa e segura + status próprio (rotas {@code /functions/v1}: textos em francês). */
  public ApiException(ErrorCode code, String message, int status) {
    this(code, message, status, Map.of(), 0);
  }

  public ApiException(ErrorCode code, int status) {
    this(code, code.defaultMessage(), status, Map.of(), 0);
  }

  public ApiException(ErrorCode code, Map<String, Object> extras) {
    this(code, code.defaultMessage(), code.status(), extras, 0);
  }

  public ApiException(ErrorCode code, long retryAfterSeconds) {
    this(code, code.defaultMessage(), code.status(), Map.of(), retryAfterSeconds);
  }

  private ApiException(
      ErrorCode code, String message, int status, Map<String, Object> extras, long retryAfter) {
    super(message, null, false, false); // sem stack trace: é fluxo normal, não falha
    this.code = code;
    this.status = status;
    this.extras = Map.copyOf(extras);
    this.retryAfterSeconds = retryAfter;
  }

  public ErrorCode code() {
    return code;
  }

  public int status() {
    return status;
  }

  public Map<String, Object> extras() {
    return extras;
  }

  public OptionalLong retryAfterSeconds() {
    return retryAfterSeconds > 0 ? OptionalLong.of(retryAfterSeconds) : OptionalLong.empty();
  }
}
