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
import fr.habitafrance.auth.model.InvitedAccount;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.model.Email;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class InvitedAccountServiceTest {
  @Mock UserRepository users;
  @Mock OneTimeTokenRepository ott;
  @Mock PasswordHasher hasher;
  @Mock TokenGenerator tokens;
  @Mock AuditTrail audit;

  private final UserId ator = new UserId(UUID.randomUUID());
  private final OneTimeToken token = new OneTimeToken("convite-token");

  private DefaultInvitedAccountService service() {
    return new DefaultInvitedAccountService(users, ott, hasher, tokens, audit, Fx.PROPS);
  }

  @Test
  void cria_conta_com_senha_aleatoria_jamais_enviada_needs_completion_e_token_de_convite() {
    ClearPassword aleatoria = new ClearPassword("aleatoria-que-ninguem-conhece");
    UserId novo = new UserId(UUID.randomUUID());
    Map<String, String> meta =
        Map.of(
            "full_name",
            "Léa",
            "type_code",
            "locataire",
            "invited_by_name",
            "Mme Martin",
            "invited_by_role",
            "proprietaire");
    when(tokens.randomPassword()).thenReturn(aleatoria);
    when(hasher.hash(aleatoria)).thenReturn(Fx.HASH);
    when(users.create(Email.of("lea@example.fr"), Fx.HASH, meta, true)).thenReturn(novo);
    when(tokens.newOneTimeToken()).thenReturn(token);

    InvitedAccount a =
        service()
            .create(
                Email.of("lea@example.fr"), Optional.of("Léa"), "Mme Martin", "proprietaire", ator);

    assertThat(a.id()).isEqualTo(novo);
    assertThat(a.token()).isEqualTo(token);
    assertThat(a.ttlSeconds()).isEqualTo(86_400);
    verify(ott)
        .issue(
            novo, TokenKind.INVITE, token.digest(), 86_400L, Optional.of(ator), Optional.empty());
    verify(audit)
        .record(
            "invite",
            Optional.of(novo),
            fr.habitafrance.auth.model.ClientContext.unknown(),
            Map.of("by", ator.toString()));
  }

  @Test
  void email_ja_cadastrado_vira_user_already_exists() {
    when(tokens.randomPassword()).thenReturn(new ClearPassword("x".repeat(20)));
    when(hasher.hash(any())).thenReturn(Fx.HASH);
    when(users.create(any(), any(), any(), anyBoolean()))
        .thenThrow(new EmailAlreadyRegisteredException());
    assertThatThrownBy(
            () -> service().create(Email.of("a@b.fr"), Optional.empty(), "X", "proprietaire", ator))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.USER_ALREADY_EXISTS));
    verify(ott, never())
        .issue(any(), any(), any(), org.mockito.ArgumentMatchers.anyLong(), any(), any());
  }

  @Test
  void reenvio_so_vale_para_conta_ainda_nao_ativada_e_emite_novo_token() {
    AuthUser pendente = Fx.needingCompletion(Fx.user());
    when(users.findById(pendente.id())).thenReturn(Optional.of(pendente));
    when(tokens.newOneTimeToken()).thenReturn(token);
    InvitedAccount a = service().reissue(pendente.id(), ator);
    assertThat(a.email()).isEqualTo(pendente.email());
    assertThat(a.fullName()).contains("Jean Dupont");
    verify(ott)
        .issue(
            pendente.id(),
            TokenKind.INVITE,
            token.digest(),
            86_400L,
            Optional.of(ator),
            Optional.empty());
  }

  @Test
  void reenvio_para_conta_ja_ativada_ou_inexistente_e_recusado() {
    AuthUser ativa = Fx.user();
    when(users.findById(ativa.id())).thenReturn(Optional.of(ativa));
    assertThatThrownBy(() -> service().reissue(ativa.id(), ator))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.VALIDATION_FAILED));
    UserId nada = new UserId(UUID.randomUUID());
    when(users.findById(nada)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service().reissue(nada, ator))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.VALIDATION_FAILED));
  }
}
