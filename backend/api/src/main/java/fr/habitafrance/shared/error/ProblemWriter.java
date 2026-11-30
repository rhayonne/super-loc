package fr.habitafrance.shared.error;

import fr.habitafrance.shared.web.FunctionsPath;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import tools.jackson.databind.json.JsonMapper;

/** Escreve o corpo de erro à mão (para filtros, que ficam fora do @RestControllerAdvice). */
public class ProblemWriter {
  private final JsonMapper mapper = JsonMapper.builder().build();

  public void write(HttpServletResponse response, ApiException e) throws IOException {
    write(null, response, e);
  }

  /** Nas rotas {@code /functions/v1} o corpo é {@code application/json} + a chave {@code error}. */
  public void write(HttpServletRequest request, HttpServletResponse response, ApiException e)
      throws IOException {
    if (response.isCommitted()) {
      return;
    }
    boolean function = request != null && FunctionsPath.matches(request);
    response.setStatus(e.status());
    e.retryAfterSeconds().ifPresent(s -> response.setHeader("Retry-After", Long.toString(s)));
    response.setContentType(function ? "application/json" : "application/problem+json");
    response.setCharacterEncoding(StandardCharsets.UTF_8.name());
    Map<String, Object> body = ErrorBody.toMap(ErrorBody.problem(e));
    if (function) {
      body.put("error", e.getMessage());
    }
    response.getWriter().write(mapper.writeValueAsString(body));
  }
}
