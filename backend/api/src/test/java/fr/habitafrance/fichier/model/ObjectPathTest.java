package fr.habitafrance.fichier.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class ObjectPathTest {

  @Test
  void caminho_normal_expoe_segmentos() {
    ObjectPath p = ObjectPath.of("chambres/0a1b/uuid.jpg");
    assertThat(p.value()).isEqualTo("chambres/0a1b/uuid.jpg");
    assertThat(p.segments()).containsExactly("chambres", "0a1b", "uuid.jpg");
    assertThat(p.segment(1)).isEqualTo("0a1b");
    assertThat(p.toString()).isEqualTo("chambres/0a1b/uuid.jpg");
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "",
        " ",
        "/abs/olute",
        "a//b",
        "a/../b",
        "../etc/passwd",
        "a/./b",
        "a/b/",
        "a/b\\c",
        "a/%2e%2e/b",
        "a/b c.png",
        "a/é.png",
        "a/b\u0000.png",
        "a/b?x=1",
        "a/b#x",
        ".hidden/x"
      })
  void caminhos_perigosos_ou_mal_formados_sao_recusados(String raw) {
    assertThatThrownBy(() -> ObjectPath.of(raw)).isInstanceOf(InvalidObjectPathException.class);
  }

  @Test
  void nulo_e_comprimento_excessivo_sao_recusados() {
    assertThatThrownBy(() -> ObjectPath.of(null)).isInstanceOf(InvalidObjectPathException.class);
    assertThatThrownBy(() -> ObjectPath.of("a/" + "b".repeat(600)))
        .isInstanceOf(InvalidObjectPathException.class);
    assertThatThrownBy(() -> ObjectPath.of("a/" + "b".repeat(129)))
        .isInstanceOf(InvalidObjectPathException.class);
  }

  @Test
  void segmento_fora_do_intervalo_e_erro_de_programacao() {
    assertThatThrownBy(() -> ObjectPath.of("a/b").segment(2))
        .isInstanceOf(IndexOutOfBoundsException.class);
  }
}
