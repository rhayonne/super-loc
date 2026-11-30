package fr.habitafrance.compte.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.service.CurrentUserService;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.support.Pessoas;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class DefaultCallerResolverTest {
  @Mock CurrentUserService users;
  @Mock ProfilRepository profils;

  private final AuthenticatedPrincipal who =
      new AuthenticatedPrincipal(UUID.randomUUID(), UUID.randomUUID());

  @Test
  void sessao_valida_devolve_identidade_e_perfil() {
    AuthUser u = Fx.user();
    when(users.current(who)).thenReturn(u);
    when(profils.find(u.id()))
        .thenReturn(Optional.of(Pessoas.profil(u.id(), TypeCompte.PROPRIETAIRE, true, 3L)));
    Appelant a = new DefaultCallerResolver(users, profils).resolve(who);
    assertThat(a.id()).isEqualTo(u.id());
    assertThat(a.email()).isEqualTo("jean@example.fr");
    assertThat(a.type()).isEqualTo(TypeCompte.PROPRIETAIRE);
    assertThat(a.isActive()).isTrue();
    assertThat(a.isActiveGestionnaire()).isTrue();
    assertThat(a.fullName()).startsWith("Nom");
    assertThat(a.toString()).doesNotContain("@");
  }

  @Test
  void sem_perfil_o_chamador_nao_tem_privilegio() {
    AuthUser u = Fx.user();
    when(users.current(who)).thenReturn(u);
    when(profils.find(u.id())).thenReturn(Optional.empty());
    Appelant a = new DefaultCallerResolver(users, profils).resolve(who);
    assertThat(a.type()).isEqualTo(TypeCompte.INCONNU);
    assertThat(a.isActive()).isFalse();
    assertThat(a.isActiveGestionnaire()).isFalse();
    assertThat(a.fullName()).isEmpty();
  }

  @Test
  void sessao_morta_vira_401() {
    when(users.current(who)).thenThrow(new ApiException(ErrorCode.SESSION_NOT_FOUND));
    assertThatThrownBy(() -> new DefaultCallerResolver(users, profils).resolve(who))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(401));
  }

  @Test
  void outros_erros_passam_intactos() {
    when(users.current(who)).thenThrow(new ApiException(ErrorCode.NOT_FOUND));
    assertThatThrownBy(() -> new DefaultCallerResolver(users, profils).resolve(who))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
  }
}
