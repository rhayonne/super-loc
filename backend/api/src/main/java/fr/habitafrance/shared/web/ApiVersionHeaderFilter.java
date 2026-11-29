package fr.habitafrance.shared.web;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Responde {@code x-supabase-api-version: 2024-01-01} SEMPRE (inclusive nos erros): o gotrue-dart
 * lê {@code code} por ele.
 */
public class ApiVersionHeaderFilter extends OncePerRequestFilter {
  public static final String HEADER = "x-supabase-api-version";
  public static final String VERSION = "2024-01-01";

  @Override
  protected void doFilterInternal(
      HttpServletRequest req, HttpServletResponse res, FilterChain chain)
      throws ServletException, IOException {
    res.setHeader(HEADER, VERSION);
    chain.doFilter(req, res);
  }
}
