package fr.habitafrance.shared.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class EmailTest {

  @Test
  void normaliza_para_minusculas_e_sem_espacos() {
    assertThat(Email.of("  Jean.Dupont@Example.FR ").value()).isEqualTo("jean.dupont@example.fr");
  }

  @ParameterizedTest
  @ValueSource(strings = {"", "   ", "sem-arroba", "a@b", "a b@c.fr", "@x.fr", "a@@x.fr"})
  void recusa_formato_invalido(String bruto) {
    assertThatThrownBy(() -> Email.of(bruto)).isInstanceOf(InvalidEmailException.class);
  }

  @Test
  void recusa_nulo_e_acima_de_254_caracteres() {
    assertThatThrownBy(() -> Email.of(null)).isInstanceOf(InvalidEmailException.class);
    assertThatThrownBy(() -> Email.of("a".repeat(250) + "@x.fr"))
        .isInstanceOf(InvalidEmailException.class);
  }

  @Test
  void igualdade_por_valor_normalizado() {
    assertThat(Email.of("A@x.fr")).isEqualTo(Email.of("a@X.fr"));
  }
}
