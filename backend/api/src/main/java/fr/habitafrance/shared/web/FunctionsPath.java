package fr.habitafrance.shared.web;

import jakarta.servlet.http.HttpServletRequest;

/**
 * Rotas {@code /functions/v1/*} (substitutas das edge functions). O {@code functions_client} do
 * supabase_flutter só decodifica o corpo se o Content-Type for exatamente {@code application/json}
 * e o app lê {@code data['error']}: por isso estas rotas respondem erro em JSON simples + a chave
 * {@code error}.
 */
public final class FunctionsPath {
  private static final String PREFIXO = "/functions/v1/";

  private FunctionsPath() {}

  public static boolean matches(HttpServletRequest request) {
    String uri = request.getRequestURI();
    return uri != null && uri.startsWith(PREFIXO);
  }
}
