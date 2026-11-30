package fr.habitafrance.shared.web;

import jakarta.servlet.http.HttpServletRequest;

/**
 * Rotas de cliente com corpo de erro « JSON simples + chave {@code error} »: {@code
 * /functions/v1/*} (substitutas das edge functions: o {@code functions_client} do supabase_flutter
 * só decodifica o corpo se o Content-Type for exatamente {@code application/json} e o app lê {@code
 * data['error']}) e {@code /storage/v1/*} (E8a: o mesmo contrato de erro para o {@code
 * StorageService}).
 */
public final class FunctionsPath {
  private static final String FUNCTIONS = "/functions/v1/";
  private static final String STORAGE = "/storage/v1/";

  private FunctionsPath() {}

  public static boolean matches(HttpServletRequest request) {
    String uri = request.getRequestURI();
    return uri != null && (uri.startsWith(FUNCTIONS) || uri.startsWith(STORAGE));
  }
}
