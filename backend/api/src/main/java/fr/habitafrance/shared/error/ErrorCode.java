package fr.habitafrance.shared.error;

/**
 * Códigos de erro e o status HTTP padrão de cada um. Os códigos em snake_case são os que o
 * gotrue-dart conhece (contrato do § 16.4 de MIGRATION_POSTGRES.md).
 */
public enum ErrorCode {
  INVALID_CREDENTIALS("invalid_credentials", 400, "Invalid login credentials"),
  BAD_JWT("bad_jwt", 401, "Invalid or missing token"),
  SESSION_NOT_FOUND("session_not_found", 403, "Session not found"),
  USER_ALREADY_EXISTS("user_already_exists", 422, "User already registered"),
  WEAK_PASSWORD("weak_password", 422, "Password does not meet the requirements"),
  SAME_PASSWORD("same_password", 422, "New password should be different from the old password"),
  REAUTHENTICATION_NEEDED("reauthentication_needed", 403, "Reauthentication needed"),
  REFRESH_TOKEN_NOT_FOUND(
      "refresh_token_not_found", 400, "Invalid Refresh Token: Refresh Token Not Found"),
  REFRESH_TOKEN_ALREADY_USED(
      "refresh_token_already_used", 400, "Invalid Refresh Token: Already Used"),
  EMAIL_NOT_CONFIRMED("email_not_confirmed", 400, "Email not confirmed"),
  LOGIN_VERIFICATION_REQUIRED(
      "login_verification_required",
      403,
      "Pour votre sécurité, la connexion à ce compte est suspendue. Si ce compte existe, un e-mail"
          + " de confirmation lui a été envoyé (vérifiez aussi vos courriers indésirables)."),
  OTP_EXPIRED("otp_expired", 400, "Lien expiré ou déjà utilisé"),
  OVER_REQUEST_RATE_LIMIT("over_request_rate_limit", 429, "Too many requests"),
  OVER_EMAIL_SEND_RATE_LIMIT("over_email_send_rate_limit", 429, "Too many e-mails requested"),
  VALIDATION_FAILED("validation_failed", 422, "Invalid request"),
  EMAIL_ADDRESS_INVALID(
      "email_address_invalid", 422, "Unable to validate email address: invalid format"),
  BAD_JSON("bad_json", 400, "Malformed request body"),
  NOT_FOUND("not_found", 404, "Not found"),
  FORBIDDEN("forbidden", 403, "Forbidden"),
  BAD_REQUEST("bad_request", 400, "Bad request"),
  METHOD_NOT_ALLOWED("method_not_allowed", 405, "Method not allowed"),
  PAYLOAD_TOO_LARGE("request_too_large", 413, "Request body too large"),
  // E8a — arquivos (/storage/v1). Mensagens FIXAS em francês (o app as exibe); nunca detalhe
  // interno.
  FILE_TOO_LARGE("file_too_large", 413, "Ce fichier est trop volumineux."),
  FILE_TYPE_NOT_ALLOWED("file_type_not_allowed", 415, "Ce type de fichier n'est pas accepté."),
  INVALID_UPLOAD("invalid_upload", 422, "Envoi de fichier invalide ou expiré."),
  UPLOAD_NOT_FOUND("upload_not_found", 409, "Le fichier n'a pas été reçu : renvoyez-le."),
  PRESIGN_NOT_ALLOWED(
      "presign_not_allowed", 400, "Ce fichier ne se lit que par téléchargement direct."),
  STORAGE_UNAVAILABLE(
      "storage_unavailable", 503, "Le stockage de fichiers est momentanément indisponible."),
  // E9a — tempo real (/realtime/v1). Mensagem fixa em francês.
  TOO_MANY_STREAMS(
      "too_many_streams",
      429,
      "Trop de connexions temps réel ouvertes. Réessayez dans un instant."),
  UNEXPECTED_FAILURE("unexpected_failure", 500, "Internal server error");

  private final String code;
  private final int status;
  private final String defaultMessage;

  ErrorCode(String code, int status, String defaultMessage) {
    this.code = code;
    this.status = status;
    this.defaultMessage = defaultMessage;
  }

  public String code() {
    return code;
  }

  public int status() {
    return status;
  }

  public String defaultMessage() {
    return defaultMessage;
  }
}
