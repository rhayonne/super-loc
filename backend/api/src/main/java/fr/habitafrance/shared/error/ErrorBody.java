package fr.habitafrance.shared.error;

import java.net.URI;
import java.util.LinkedHashMap;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;

/**
 * Corpo de erro único: RFC 9457 (ProblemDetail) + as chaves que o gotrue-dart lê ({@code code},
 * {@code error_code}, {@code msg}, {@code message}).
 */
public final class ErrorBody {
  private ErrorBody() {}

  public static ProblemDetail problem(ApiException e) {
    return problem(e.code(), e.status(), e.getMessage(), e.extras());
  }

  public static ProblemDetail problem(
      ErrorCode code, int status, String message, Map<String, Object> extras) {
    ProblemDetail p = ProblemDetail.forStatusAndDetail(HttpStatus.valueOf(status), message);
    p.setType(URI.create("urn:habitafrance:error:" + code.code()));
    p.setTitle(HttpStatus.valueOf(status).getReasonPhrase());
    p.setProperty("code", code.code());
    p.setProperty("error_code", code.code());
    p.setProperty("msg", message);
    p.setProperty("message", message);
    extras.forEach(p::setProperty);
    return p;
  }

  /** Achata o ProblemDetail num mapa JSON (para filtros que escrevem a resposta à mão). */
  public static Map<String, Object> toMap(ProblemDetail p) {
    Map<String, Object> m = new LinkedHashMap<>();
    m.put("type", p.getType().toString());
    m.put("title", p.getTitle());
    m.put("status", p.getStatus());
    m.put("detail", p.getDetail());
    if (p.getProperties() != null) {
      m.putAll(p.getProperties());
    }
    return m;
  }
}
