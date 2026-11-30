package fr.habitafrance.fichier.config;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.error.ProblemWriter;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.web.filter.OncePerRequestFilter;

/** 503 uniforme enquanto os arquivos não estão configurados (preflight CORS passa). */
public class StorageAvailabilityFilter extends OncePerRequestFilter {
  private final StorageProperties props;
  private final ProblemWriter writer;

  public StorageAvailabilityFilter(StorageProperties props, ProblemWriter writer) {
    this.props = props;
    this.writer = writer;
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest req, HttpServletResponse res, FilterChain chain)
      throws ServletException, IOException {
    if (!props.enabled() && !"OPTIONS".equals(req.getMethod())) {
      writer.write(req, res, new ApiException(ErrorCode.STORAGE_UNAVAILABLE));
      return;
    }
    chain.doFilter(req, res);
  }
}
