package fr.habitafrance.shared.web;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.error.ProblemWriter;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ReadListener;
import jakarta.servlet.ServletException;
import jakarta.servlet.ServletInputStream;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletRequestWrapper;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.web.filter.OncePerRequestFilter;

/** Corpo ≤ 16 KiB em /auth/v1/*: recusa pelo Content-Length e limita também o fluxo (chunked). */
public class RequestSizeLimitFilter extends OncePerRequestFilter {
  public static final int MAX_BYTES = 16 * 1024;
  private final ProblemWriter writer;

  public RequestSizeLimitFilter(ProblemWriter writer) {
    this.writer = writer;
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest req, HttpServletResponse res, FilterChain chain)
      throws ServletException, IOException {
    if (req.getContentLengthLong() > MAX_BYTES) {
      writer.write(req, res, new ApiException(ErrorCode.PAYLOAD_TOO_LARGE));
      return;
    }
    chain.doFilter(new Limited(req), res);
  }

  private static final class Limited extends HttpServletRequestWrapper {
    Limited(HttpServletRequest request) {
      super(request);
    }

    @Override
    public ServletInputStream getInputStream() throws IOException {
      ServletInputStream in = super.getInputStream();
      return new ServletInputStream() {
        private long lidos;

        @Override
        public int read() throws IOException {
          int b = in.read();
          if (b >= 0 && ++lidos > MAX_BYTES) {
            throw new RequestTooLargeException();
          }
          return b;
        }

        @Override
        public int read(byte[] buf, int off, int len) throws IOException {
          int n = in.read(buf, off, len);
          if (n > 0) {
            lidos += n;
            if (lidos > MAX_BYTES) {
              throw new RequestTooLargeException();
            }
          }
          return n;
        }

        @Override
        public boolean isFinished() {
          return in.isFinished();
        }

        @Override
        public boolean isReady() {
          return in.isReady();
        }

        @Override
        public void setReadListener(ReadListener l) {
          in.setReadListener(l);
        }
      };
    }
  }
}
