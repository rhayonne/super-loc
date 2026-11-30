package fr.habitafrance.shared.error;

import fr.habitafrance.shared.web.FunctionsPath;
import fr.habitafrance.shared.web.RequestTooLargeException;
import jakarta.servlet.http.HttpServletRequest;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.HttpMediaTypeNotSupportedException;
import org.springframework.web.HttpRequestMethodNotSupportedException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.servlet.resource.NoResourceFoundException;

/**
 * Erros uniformes (RFC 9457 + chaves do gotrue-dart). NUNCA devolve stack trace, mensagem de
 * exceção interna nem dado pessoal; no log vai só a CLASSE da exceção.
 */
@RestControllerAdvice
@Order(Ordered.HIGHEST_PRECEDENCE)
public class GlobalExceptionHandler {
  private static final Logger LOG = LoggerFactory.getLogger(GlobalExceptionHandler.class);

  @ExceptionHandler(ApiException.class)
  ResponseEntity<ProblemDetail> api(ApiException e, HttpServletRequest request) {
    ResponseEntity.BodyBuilder b = ResponseEntity.status(e.status());
    e.retryAfterSeconds().ifPresent(s -> b.header(HttpHeaders.RETRY_AFTER, Long.toString(s)));
    ProblemDetail p = ErrorBody.problem(e);
    if (FunctionsPath.matches(request)) {
      // functions_client: só decodifica application/json e o app lê data['error']
      p.setProperty("error", e.getMessage());
      b.contentType(MediaType.APPLICATION_JSON);
    }
    // o cliente do SSE pede `Accept: text/event-stream`: sem tipo explícito a negociação daria 406
    // e o erro (401/429/503) perderia o corpo
    if (request.getRequestURI().startsWith("/realtime/v1")) {
      b.contentType(MediaType.APPLICATION_PROBLEM_JSON);
    }
    return b.body(p);
  }

  @ExceptionHandler({
    MethodArgumentNotValidException.class,
    MissingServletRequestParameterException.class,
    MethodArgumentTypeMismatchException.class
  })
  ResponseEntity<ProblemDetail> validacao(Exception e, HttpServletRequest request) {
    return api(new ApiException(ErrorCode.VALIDATION_FAILED), request);
  }

  @ExceptionHandler(HttpMessageNotReadableException.class)
  ResponseEntity<ProblemDetail> corpoIlegivel(
      HttpMessageNotReadableException e, HttpServletRequest request) {
    for (Throwable c = e; c != null; c = c.getCause()) {
      if (c instanceof RequestTooLargeException) {
        return api(new ApiException(ErrorCode.PAYLOAD_TOO_LARGE), request);
      }
    }
    return api(new ApiException(ErrorCode.BAD_JSON), request);
  }

  @ExceptionHandler(HttpRequestMethodNotSupportedException.class)
  ResponseEntity<ProblemDetail> metodo(
      HttpRequestMethodNotSupportedException e, HttpServletRequest request) {
    return api(new ApiException(ErrorCode.METHOD_NOT_ALLOWED), request);
  }

  @ExceptionHandler(HttpMediaTypeNotSupportedException.class)
  ResponseEntity<ProblemDetail> tipoMidia(
      HttpMediaTypeNotSupportedException e, HttpServletRequest request) {
    return api(new ApiException(ErrorCode.VALIDATION_FAILED, 415), request);
  }

  @ExceptionHandler(NoResourceFoundException.class)
  ResponseEntity<ProblemDetail> naoEncontrado(
      NoResourceFoundException e, HttpServletRequest request) {
    return api(new ApiException(ErrorCode.NOT_FOUND), request);
  }

  @ExceptionHandler(Exception.class)
  ResponseEntity<ProblemDetail> inesperado(Exception e, HttpServletRequest request) {
    LOG.error("falha inesperada ({})", e.getClass().getName());
    return api(new ApiException(ErrorCode.UNEXPECTED_FAILURE), request);
  }
}
