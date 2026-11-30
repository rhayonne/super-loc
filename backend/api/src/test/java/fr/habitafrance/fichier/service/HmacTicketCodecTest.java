package fr.habitafrance.fichier.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileType;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.model.UploadTicket;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Instant;
import java.util.Base64;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class HmacTicketCodecTest {
  private static final UUID UID = UUID.fromString("11111111-2222-3333-4444-555555555555");
  private final Clock now = Fixtures.clockAt("2026-12-01T10:00:00Z");
  private final HmacTicketCodec codec =
      new HmacTicketCodec(Fixtures.KEY.getBytes(StandardCharsets.UTF_8), now);

  private UploadTicket ticket(Instant exp) {
    return new UploadTicket(
        UID,
        StorageObject.parse(BucketName.PHOTOS, "chambres/" + UID + "/abc.jpg"),
        UID + "/def",
        FileType.JPEG,
        1234,
        exp);
  }

  @Test
  void ida_e_volta_preserva_tudo() {
    UploadTicket t = ticket(Instant.parse("2026-12-01T10:15:00Z"));
    assertThat(codec.decode(codec.encode(t))).contains(t);
  }

  @Test
  void adulterar_qualquer_caractere_invalida() {
    String token = codec.encode(ticket(Instant.parse("2026-12-01T10:15:00Z")));
    for (int i = 0; i < token.length(); i += 7) {
      char c = token.charAt(i);
      if (c == '.') {
        continue;
      }
      char outro = c == 'A' ? 'B' : 'A';
      String adulterado = token.substring(0, i) + outro + token.substring(i + 1);
      assertThat(codec.decode(adulterado)).as("posição " + i).isEmpty();
    }
  }

  @Test
  void outra_chave_nao_valida() {
    HmacTicketCodec outro =
        new HmacTicketCodec("z".repeat(48).getBytes(StandardCharsets.UTF_8), now);
    assertThat(outro.decode(codec.encode(ticket(Instant.parse("2026-12-01T10:15:00Z"))))).isEmpty();
  }

  @Test
  void expirado_nao_vale() {
    String token = codec.encode(ticket(Instant.parse("2026-12-01T09:59:59Z")));
    assertThat(codec.decode(token)).isEmpty();
    assertThat(codec.decode(codec.encode(ticket(Instant.parse("2026-12-01T10:00:00Z"))))).isEmpty();
  }

  @Test
  void lixo_nulo_e_formato_errado_nao_valem() {
    assertThat(codec.decode(null)).isEmpty();
    assertThat(codec.decode("")).isEmpty();
    assertThat(codec.decode("sem-ponto")).isEmpty();
    assertThat(codec.decode("a.b.c")).isEmpty();
    assertThat(codec.decode("!!!.???")).isEmpty();
    assertThat(codec.decode("x".repeat(5000))).isEmpty();
  }

  @Test
  void conteudo_assinado_mas_malformado_nao_vale() {
    // quem tem a chave poderia assinar lixo: o decode ainda assim valida cada campo
    for (String payload :
        new String[] {
          "1|nao-e-uuid|photos|chambres/x/y.jpg|k|image/jpeg|10|9999999999",
          "2|" + UID + "|photos|chambres/" + UID + "/y.jpg|k|image/jpeg|10|9999999999",
          "1|" + UID + "|nope|chambres/" + UID + "/y.jpg|k|image/jpeg|10|9999999999",
          "1|" + UID + "|photos|../x|k|image/jpeg|10|9999999999",
          "1|" + UID + "|photos|chambres/" + UID + "/y.jpg|k|text/html|10|9999999999",
          "1|" + UID + "|photos|chambres/" + UID + "/y.jpg|k|image/jpeg|dez|9999999999",
          "1|" + UID + "|photos|chambres/" + UID + "/y.jpg|k|image/jpeg|10",
        }) {
      assertThat(codec.decode(codec.signRaw(payload))).as(payload).isEmpty();
    }
  }

  @Test
  void chave_curta_e_recusada_na_construcao() {
    assertThatThrownBy(() -> new HmacTicketCodec(new byte[31], now))
        .isInstanceOf(IllegalArgumentException.class);
    assertThat(Base64.getUrlEncoder()).isNotNull();
  }

  @Test
  void algoritmo_inexistente_vira_erro_de_estado_sem_vazar_detalhe() {
    assertThatThrownBy(() -> HmacTicketCodec.hmac("NoSuchMac", new byte[32], new byte[1]))
        .isInstanceOf(IllegalStateException.class);
  }

  @Test
  void bits_sobrando_no_base64_nao_geram_um_segundo_recibo_valido() {
    String token = codec.encode(ticket(Instant.parse("2026-12-01T10:15:00Z")));
    String[] p = token.split("\\.");
    // troca o último caractere da assinatura por outro que decodifica nos MESMOS bytes (bits de
    // sobra)
    String alfabeto = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    int achou = 0;
    for (char c : alfabeto.toCharArray()) {
      if (c != p[1].charAt(p[1].length() - 1)) {
        String variante = p[0] + "." + p[1].substring(0, p[1].length() - 1) + c;
        assertThat(codec.decode(variante)).as(variante).isEmpty();
        achou++;
      }
    }
    assertThat(achou).isEqualTo(63);
  }
}
