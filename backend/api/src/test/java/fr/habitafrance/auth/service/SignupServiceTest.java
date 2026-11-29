package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.EmailAlreadyRegisteredException;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.model.Email;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class SignupServiceTest {
  @Mock UserRepository users;
  @Mock PasswordHasher hasher;
  @Mock SessionOpener opener;
  @Mock AuditTrail audit;

  private DefaultSignupService service() {
    return new DefaultSignupService(users, hasher, opener, audit);
  }

  private final ClearPassword senha = new ClearPassword("senhaSegura1");
  private final Map<String, String> meta = Map.of("full_name", "Jean", "type_code", "proprietaire");

  @Test
  void cria_conta_com_hash_sem_needs_completion_e_abre_sessao_signup() {
    AuthUser u = Fx.user();
    IssuedSession s = org.mockito.Mockito.mock(IssuedSession.class);
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.create(Email.of("jean@example.fr"), Fx.HASH, meta, false)).thenReturn(u.id());
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.open(u, SessionOrigin.SIGNUP, Fx.CTX)).thenReturn(s);

    assertThat(service().signup("Jean@Example.fr", senha, meta, Fx.CTX)).isSameAs(s);
    verify(audit).record("signup", Optional.of(u.id()), Fx.CTX, Map.of());
  }

  @Test
  void senha_fraca_vira_weak_password_com_motivos_e_nao_toca_no_banco() {
    assertThatThrownBy(() -> service().signup("a@b.fr", new ClearPassword("curta"), meta, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.WEAK_PASSWORD);
              assertThat(e.extras()).containsKey("weak_password");
            });
    verify(users, never()).create(any(), any(), any(), anyBoolean());
  }

  @Test
  void email_invalido_vira_email_address_invalid() {
    assertThatThrownBy(() -> service().signup("sem-arroba", senha, meta, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.EMAIL_ADDRESS_INVALID));
  }

  @Test
  void email_duplicado_vira_user_already_exists_depois_de_gastar_o_hash() {
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.create(any(), any(), any(), anyBoolean()))
        .thenThrow(new EmailAlreadyRegisteredException());
    assertThatThrownBy(() -> service().signup("jean@example.fr", senha, meta, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.USER_ALREADY_EXISTS));
    verify(hasher).hash(senha);
  }

  @Test
  void telefone_repetido_vira_500_com_a_mensagem_que_o_app_ja_trata() {
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.create(any(), any(), any(), anyBoolean()))
        .thenThrow(new PhoneAlreadyUsedException());
    assertThatThrownBy(() -> service().signup("jean@example.fr", senha, meta, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.UNEXPECTED_FAILURE);
              assertThat(e.getMessage()).isEqualTo("Database error saving new user");
            });
  }

  @Test
  void usuario_sumiu_logo_apos_criar_e_falha_interna() {
    AuthUser u = Fx.user();
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.create(any(), any(), any(), anyBoolean())).thenReturn(u.id());
    when(users.findById(u.id())).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service().signup("jean@example.fr", senha, meta, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.UNEXPECTED_FAILURE));
  }
}
