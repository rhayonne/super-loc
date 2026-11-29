package fr.habitafrance.auth.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import fr.habitafrance.auth.model.AccessToken;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.RefreshToken;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.service.PasswordLoginService;
import fr.habitafrance.auth.service.RefreshService;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.error.GlobalExceptionHandler;
import fr.habitafrance.shared.web.ClientIpResolver;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

/**
 * Fatia web: o controller só valida, mapeia DTO e devolve status; as regras são do serviço
 * (mockado).
 */
@WebMvcTest(TokenController.class)
@AutoConfigureMockMvc(addFilters = false)
@Import({RequestContexts.class, GlobalExceptionHandler.class, TokenControllerTest.Beans.class})
class TokenControllerTest {
  static class Beans {
    @Bean
    ClientIpResolver ips() {
      return new ClientIpResolver(false);
    }
  }

  @Autowired MockMvc mvc;
  @MockitoBean PasswordLoginService login;
  @MockitoBean RefreshService refresh;

  @Test
  void password_grant_valido_devolve_sessao_em_snake_case() throws Exception {
    IssuedSession s =
        new IssuedSession(
            new SessionId(UUID.randomUUID()),
            new AccessToken("jwt-x"),
            900,
            1_800_000_000L,
            new RefreshToken("refresh-x"),
            Fx.user(),
            SessionOrigin.PASSWORD);
    when(login.login(any(), any(), any())).thenReturn(s);
    mvc.perform(
            post("/auth/v1/token?grant_type=password")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\"jean@example.fr\",\"password\":\"senhaSegura123\"}"))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.access_token").value("jwt-x"))
        .andExpect(jsonPath("$.refresh_token").value("refresh-x"))
        .andExpect(jsonPath("$.token_type").value("bearer"))
        .andExpect(jsonPath("$.expires_in").value(900))
        .andExpect(jsonPath("$.user.email").value("jean@example.fr"))
        .andExpect(jsonPath("$.user.is_anonymous").value(false))
        .andExpect(jsonPath("$.user.user_metadata.needs_completion").value(false));
    verify(login)
        .login(
            org.mockito.ArgumentMatchers.eq("jean@example.fr"),
            org.mockito.ArgumentMatchers.eq(new ClearPassword("senhaSegura123")),
            any());
  }

  @Test
  void erro_de_negocio_vira_problem_detail_com_as_chaves_do_gotrue() throws Exception {
    when(login.login(any(), any(), any()))
        .thenThrow(new ApiException(ErrorCode.INVALID_CREDENTIALS));
    mvc.perform(
            post("/auth/v1/token?grant_type=password")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\"a@b.fr\",\"password\":\"x\"}"))
        .andExpect(status().isBadRequest())
        .andExpect(content().contentTypeCompatibleWith("application/problem+json"))
        .andExpect(jsonPath("$.code").value("invalid_credentials"))
        .andExpect(jsonPath("$.error_code").value("invalid_credentials"))
        .andExpect(jsonPath("$.msg").value("Invalid login credentials"))
        .andExpect(jsonPath("$.status").value(400));
  }

  @Test
  void corpo_sem_campos_obrigatorios_e_422_e_nem_chama_o_servico() throws Exception {
    mvc.perform(
            post("/auth/v1/token?grant_type=password")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{}"))
        .andExpect(status().isUnprocessableContent())
        .andExpect(jsonPath("$.code").value("validation_failed"));
    verify(login, never()).login(any(), any(), any());
  }

  @Test
  void refresh_grant_chama_o_servico_de_refresh() throws Exception {
    when(refresh.refresh(any(), any()))
        .thenThrow(new ApiException(ErrorCode.REFRESH_TOKEN_NOT_FOUND));
    mvc.perform(
            post("/auth/v1/token?grant_type=refresh_token")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"refresh_token\":\"abc\"}"))
        .andExpect(status().isBadRequest())
        .andExpect(jsonPath("$.code").value("refresh_token_not_found"));
  }
}
