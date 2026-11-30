package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.InvitedAccount;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.model.Email;
import java.time.Instant;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

/** E4: telefone/nascimento no convite e link de redefinição (conta já ativada). */
@ExtendWith(MockitoExtension.class)
class InvitedAccountResetTest {
  @Mock UserRepository users;
  @Mock OneTimeTokenRepository ott;
  @Mock PasswordHasher hasher;
  @Mock TokenGenerator tokens;
  @Mock AuditTrail audit;

  private final UserId ator = new UserId(UUID.randomUUID());
  private final OneTimeToken token = new OneTimeToken("reset-token");

  private DefaultInvitedAccountService service() {
    return new DefaultInvitedAccountService(users, ott, hasher, tokens, audit, Fx.PROPS);
  }

  @Test
  void convite_leva_telefone_e_nascimento_na_metadata_whitelisted() {
    UserId novo = new UserId(UUID.randomUUID());
    when(tokens.randomPassword()).thenReturn(new ClearPassword("x".repeat(24)));
    when(hasher.hash(any())).thenReturn(Fx.HASH);
    when(tokens.newOneTimeToken()).thenReturn(token);
    Map<String, String> meta =
        Map.of(
            "full_name", "Léa",
            "phone", "+33612345678",
            "date_of_birth", "1999-01-02",
            "type_code", "locataire",
            "invited_by_name", "Mme M",
            "invited_by_role", "proprietaire");
    when(users.create(Email.of("lea@example.fr"), Fx.HASH, meta, true)).thenReturn(novo);
    InvitedAccount a =
        service()
            .create(
                Email.of("lea@example.fr"),
                Optional.of("Léa"),
                Optional.of("+33612345678"),
                Optional.of("1999-01-02"),
                "Mme M",
                "proprietaire",
                ator);
    assertThat(a.id()).isEqualTo(novo);
  }

  @Test
  void telefone_ja_usado_vira_erro_de_validacao_nao_500() {
    when(tokens.randomPassword()).thenReturn(new ClearPassword("x".repeat(24)));
    when(hasher.hash(any())).thenReturn(Fx.HASH);
    when(users.create(any(), any(), any(), anyBoolean()))
        .thenThrow(new PhoneAlreadyUsedException());
    assertThatThrownBy(
            () -> service().create(Email.of("a@b.fr"), Optional.empty(), "X", "proprietaire", ator))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.VALIDATION_FAILED));
  }

  @Test
  void reset_emite_token_recovery_para_conta_ativada_e_audita() {
    var ativa = Fx.user();
    when(users.findById(ativa.id())).thenReturn(Optional.of(ativa));
    when(tokens.newOneTimeToken()).thenReturn(token);
    InvitedAccount a = service().issueReset(ativa.id(), ator);
    assertThat(a.token()).isEqualTo(token);
    assertThat(a.fullName()).contains("Jean Dupont");
    verify(ott)
        .issue(
            ativa.id(),
            TokenKind.RECOVERY,
            token.digest(),
            86_400L,
            Optional.of(ator),
            Optional.empty());
    verify(audit).record(any(), any(), any(), any());
  }

  @Test
  void reset_de_conta_apagada_ou_inexistente_e_404() {
    var apagada =
        Fx.with(Fx.user(), Optional.empty(), Optional.empty(), Optional.of(Instant.now()));
    when(users.findById(apagada.id())).thenReturn(Optional.of(apagada));
    assertThatThrownBy(() -> service().issueReset(apagada.id(), ator))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
    UserId nada = new UserId(UUID.randomUUID());
    when(users.findById(nada)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service().issueReset(nada, ator))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
  }
}
