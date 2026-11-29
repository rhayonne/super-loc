package fr.habitafrance.auth.http;

import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.MACSigner;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Base64;
import java.util.Date;

/** Fabrica JWTs (válidos e forjados) para os testes T9/T18. */
final class JwtForge {
  private JwtForge() {}

  static String secret() {
    return System.getenv("AUTH_JWT_SECRET");
  }

  static String sessionIdOf(String jwt) throws Exception {
    return SignedJWT.parse(jwt).getJWTClaimsSet().getStringClaim("session_id");
  }

  static String signed(
      String sub, String sid, String role, String aud, long expiraEmSegundos, String chave)
      throws Exception {
    Instant agora = Instant.now();
    JWTClaimsSet claims =
        new JWTClaimsSet.Builder()
            .subject(sub)
            .audience(aud)
            .claim("role", role)
            .claim("session_id", sid)
            .issueTime(Date.from(agora.minusSeconds(600)))
            .expirationTime(Date.from(agora.plusSeconds(expiraEmSegundos)))
            .build();
    SignedJWT jwt = new SignedJWT(new JWSHeader(JWSAlgorithm.HS256), claims);
    jwt.sign(new MACSigner(chave.getBytes(StandardCharsets.UTF_8)));
    return jwt.serialize();
  }

  static String none(String sub, String sid) {
    Base64.Encoder e = Base64.getUrlEncoder().withoutPadding();
    long exp = Instant.now().plusSeconds(900).getEpochSecond();
    String cab =
        e.encodeToString("{\"alg\":\"none\",\"typ\":\"JWT\"}".getBytes(StandardCharsets.UTF_8));
    String corpo =
        e.encodeToString(
            ("{\"sub\":\""
                    + sub
                    + "\",\"role\":\"authenticated\",\"aud\":\"authenticated\",\"session_id\":\""
                    + sid
                    + "\",\"exp\":"
                    + exp
                    + "}")
                .getBytes(StandardCharsets.UTF_8));
    return cab + "." + corpo + ".";
  }
}
