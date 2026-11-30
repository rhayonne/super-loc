package fr.habitafrance.fichier.model;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.charset.StandardCharsets;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class FileTypeTest {
  private static byte[] b(int... v) {
    byte[] r = new byte[v.length];
    for (int i = 0; i < v.length; i++) {
      r[i] = (byte) v[i];
    }
    return r;
  }

  @Test
  void tipo_pelo_content_type_exato_e_sem_parametros() {
    assertThat(FileType.ofContentType("image/jpeg")).contains(FileType.JPEG);
    assertThat(FileType.ofContentType("IMAGE/PNG")).contains(FileType.PNG);
    assertThat(FileType.ofContentType("image/webp")).contains(FileType.WEBP);
    assertThat(FileType.ofContentType("application/pdf")).contains(FileType.PDF);
    // gif saiu do contrato; html/svg/params nunca entram
    assertThat(FileType.ofContentType("image/gif")).isEmpty();
    assertThat(FileType.ofContentType("image/svg+xml")).isEmpty();
    assertThat(FileType.ofContentType("text/html")).isEmpty();
    assertThat(FileType.ofContentType("image/png; charset=utf-8")).isEmpty();
    assertThat(FileType.ofContentType("image/jpg")).isEmpty();
    assertThat(FileType.ofContentType("")).isEmpty();
    assertThat(FileType.ofContentType(null)).isEmpty();
  }

  @Test
  void extensao_e_content_type_canonicos() {
    assertThat(FileType.JPEG.extension()).isEqualTo("jpg");
    assertThat(FileType.JPEG.contentType()).isEqualTo("image/jpeg");
    assertThat(FileType.PDF.extension()).isEqualTo("pdf");
  }

  @Test
  void assinatura_binaria_confere_com_o_tipo_declarado() {
    byte[] jpeg = b(0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 'J', 'F', 'I', 'F', 0, 1);
    byte[] png = b(0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13);
    byte[] webp = "RIFF\u0010\u0000\u0000\u0000WEBPVP8 ".getBytes(StandardCharsets.ISO_8859_1);
    byte[] pdf = "%PDF-1.7\n%".getBytes(StandardCharsets.ISO_8859_1);
    byte[] html = "<html><script>alert(1)</script>".getBytes(StandardCharsets.ISO_8859_1);

    assertThat(FileType.JPEG.matches(jpeg)).isTrue();
    assertThat(FileType.PNG.matches(png)).isTrue();
    assertThat(FileType.WEBP.matches(webp)).isTrue();
    assertThat(FileType.PDF.matches(pdf)).isTrue();

    // cada tipo recusa a assinatura dos outros e o conteúdo ativo
    for (FileType t : FileType.values()) {
      assertThat(t.matches(html)).as(t.name()).isFalse();
      assertThat(t.matches(new byte[0])).as(t.name()).isFalse();
      assertThat(t.matches(b(0xFF))).as(t.name()).isFalse();
    }
    assertThat(FileType.PNG.matches(jpeg)).isFalse();
    assertThat(FileType.JPEG.matches(png)).isFalse();
    assertThat(FileType.PDF.matches(png)).isFalse();
    // RIFF sem WEBP (ex.: WAV/AVI) não é webp
    assertThat(
            FileType.WEBP.matches(
                "RIFF\u0010\u0000\u0000\u0000AVI LIST".getBytes(StandardCharsets.ISO_8859_1)))
        .isFalse();
    assertThat(FileType.WEBP.matches("RIFF".getBytes(StandardCharsets.ISO_8859_1))).isFalse();
  }

  @Test
  void bytes_necessarios_cobrem_a_maior_assinatura() {
    assertThat(FileType.HEAD_BYTES).isGreaterThanOrEqualTo(12);
    assertThat(Optional.of(FileType.PNG)).isPresent();
  }
}
