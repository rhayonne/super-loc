package fr.habitafrance.shared.security;

import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.error.ProblemWriter;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.shared.web.ApiVersionHeaderFilter;
import fr.habitafrance.shared.web.ClientIpResolver;
import fr.habitafrance.shared.web.RequestSizeLimitFilter;
import java.util.List;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configurers.HeadersConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.AnonymousAuthenticationFilter;
import org.springframework.security.web.header.HeaderWriterFilter;
import org.springframework.security.web.header.writers.ReferrerPolicyHeaderWriter;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.CorsConfigurationSource;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;
import org.springframework.web.filter.CorsFilter;

/**
 * Stateless (Bearer, sem cookies, sem CSRF), CORS estrito por lista, cabeçalhos de segurança, e as
 * únicas rotas públicas são as do contrato. Qualquer outra exige token válido.
 */
@Configuration
public class SecurityConfig {

  @Bean
  ProblemWriter problemWriter() {
    return new ProblemWriter();
  }

  @Bean
  SecurityFilterChain filterChain(
      HttpSecurity http,
      AccessTokenVerifier verifier,
      ProblemWriter writer,
      RateLimiter limiter,
      ClientIpResolver ips,
      RateLimitProperties rateProps,
      CorsConfigurationSource cors)
      throws Exception {
    RateLimitFilter rateLimit = new RateLimitFilter(limiter, ips, writer, rateProps);
    http.csrf(c -> c.disable())
        .formLogin(f -> f.disable())
        .httpBasic(b -> b.disable())
        .logout(l -> l.disable())
        .requestCache(r -> r.disable())
        .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
        .cors(c -> c.configurationSource(cors))
        .headers(
            h ->
                h.contentTypeOptions(Customizer.withDefaults())
                    .frameOptions(HeadersConfigurer.FrameOptionsConfig::deny)
                    .referrerPolicy(
                        r -> r.policy(ReferrerPolicyHeaderWriter.ReferrerPolicy.NO_REFERRER))
                    .contentSecurityPolicy(
                        c -> c.policyDirectives("default-src 'none'; frame-ancestors 'none'"))
                    .httpStrictTransportSecurity(
                        s -> s.includeSubDomains(true).maxAgeInSeconds(31_536_000))
                    .permissionsPolicyHeader(
                        p -> p.policy("geolocation=(), camera=(), microphone=()")))
        .authorizeHttpRequests(
            a ->
                a.requestMatchers(HttpMethod.OPTIONS, "/**")
                    .permitAll()
                    .requestMatchers(
                        HttpMethod.POST,
                        "/auth/v1/signup",
                        "/auth/v1/token",
                        "/auth/v1/recover",
                        "/auth/v1/redeem")
                    .permitAll()
                    .requestMatchers(HttpMethod.GET, "/auth/v1/health")
                    .permitAll()
                    .requestMatchers(
                        "/auth/v1/logout",
                        "/auth/v1/user",
                        "/auth/v1/password/change",
                        "/auth/v1/password/set")
                    .authenticated()
                    // notify-proprietaire é pública de propósito: roda logo após o signup, antes de
                    // existir sessão (as proteções estão no serviço). As demais exigem o nosso JWT.
                    .requestMatchers(HttpMethod.POST, "/functions/v1/notify-proprietaire")
                    .permitAll()
                    .requestMatchers("/functions/v1/**")
                    .authenticated()
                    // arquivos (E8a): tudo exige o nosso JWT; as fotos públicas não passam por aqui
                    // (gateway -> Garage)
                    .requestMatchers("/storage/v1/**")
                    .authenticated()
                    // tempo real (E9a): só o nosso JWT; a sessão é validada pelo serviço
                    .requestMatchers("/realtime/v1/**")
                    .authenticated()
                    // o resto cai no 404/405 do MVC (corpo de erro uniforme)
                    .anyRequest()
                    .permitAll())
        .exceptionHandling(
            e ->
                e.authenticationEntryPoint(
                    (req, res, ex) -> writer.write(req, res, new ApiException(ErrorCode.BAD_JWT))))
        .addFilterBefore(new ApiVersionHeaderFilter(), HeaderWriterFilter.class)
        .addFilterAfter(new RequestSizeLimitFilter(writer), CorsFilter.class)
        .addFilterAfter(rateLimit, RequestSizeLimitFilter.class)
        .addFilterBefore(new BearerTokenFilter(verifier), AnonymousAuthenticationFilter.class);
    return http.build();
  }

  /** CORS ESTRITO: só as origens de ALLOWED_ORIGINS; sem credenciais (Bearer, não cookies). */
  @Bean
  CorsConfigurationSource corsConfigurationSource(AppProperties props) {
    CorsConfiguration c = new CorsConfiguration();
    c.setAllowedOrigins(props.allowedOrigins());
    c.setAllowedMethods(List.of("GET", "POST", "PUT", "DELETE", "OPTIONS"));
    c.setAllowedHeaders(
        List.of(
            "authorization",
            "apikey",
            "content-type",
            "x-client-info",
            "x-supabase-api-version",
            // enviados pelo supabase_flutter 2.x (web): sem eles o preflight do navegador falha
            "x-supabase-client-platform",
            "x-supabase-client-platform-version",
            "x-retry-count",
            // SSE por fetch (E9a): o cliente reenvia o cursor do último evento
            "last-event-id"));
    c.setExposedHeaders(List.of("x-supabase-api-version", "retry-after"));
    c.setAllowCredentials(false);
    c.setMaxAge(3600L);
    UrlBasedCorsConfigurationSource src = new UrlBasedCorsConfigurationSource();
    src.registerCorsConfiguration("/**", c);
    return src;
  }
}
