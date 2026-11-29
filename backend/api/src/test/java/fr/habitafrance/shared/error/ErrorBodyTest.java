package fr.habitafrance.shared.error;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.http.ProblemDetail;

class ErrorBodyTest {

  @Test
  void problem_detail_traz_os_campos_que_o_gotrue_dart_le() {
    ProblemDetail p = ErrorBody.problem(new ApiException(ErrorCode.INVALID_CREDENTIALS));
    Map<String, Object> m = ErrorBody.toMap(p);
    assertThat(m)
        .containsEntry("status", 400)
        .containsEntry("code", "invalid_credentials")
        .containsEntry("error_code", "invalid_credentials")
        .containsEntry("msg", "Invalid login credentials")
        .containsEntry("message", "Invalid login credentials")
        .containsKeys("type", "title", "detail");
  }

  @Test
  void extras_do_weak_password_vao_no_corpo() {
    ProblemDetail p =
        ErrorBody.problem(
            new ApiException(
                ErrorCode.WEAK_PASSWORD,
                Map.of("weak_password", Map.of("reasons", java.util.List.of("length")))));
    assertThat(ErrorBody.toMap(p)).containsKey("weak_password");
    assertThat(p.getStatus()).isEqualTo(422);
  }

  @Test
  void status_pode_ser_sobrescrito_para_o_caso_put_user() {
    ProblemDetail p = ErrorBody.problem(new ApiException(ErrorCode.REAUTHENTICATION_NEEDED, 422));
    assertThat(p.getStatus()).isEqualTo(422);
  }
}
