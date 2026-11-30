package fr.habitafrance.fichier.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class UploadDestinationTest {
  private static final UUID UID = UUID.fromString("11111111-2222-3333-4444-555555555555");
  private static final String RAND = "0123456789abcdef0123456789abcdef";

  @Test
  void pasta_simples_vai_para_fotos_publicas_com_o_uid_do_chamador() {
    UploadDestination d = UploadDestination.parse("chambres");
    assertThat(d.area()).isEqualTo(StorageArea.PUBLIC_PHOTO);
    StorageObject o = d.newObject(UID, RAND, FileType.JPEG);
    assertThat(o.bucket()).isEqualTo(BucketName.PHOTOS);
    assertThat(o.path().value()).isEqualTo("chambres/" + UID + "/" + RAND + ".jpg");
    assertThat(o.isOwnedBy(UID)).isTrue();
  }

  @Test
  void assinaturas_e_cofre_vao_para_documents() {
    assertThat(
            UploadDestination.parse("signatures").newObject(UID, RAND, FileType.PNG).path().value())
        .isEqualTo("signatures/" + UID + "/" + RAND + ".png");
    StorageObject c = UploadDestination.parse("coffre").newObject(UID, RAND, FileType.PDF);
    assertThat(c.bucket()).isEqualTo(BucketName.DOCUMENTS);
    assertThat(c.area()).isEqualTo(StorageArea.COFFRE);
    // o CHECK documents_locataire_path_chk exige coffre/<owner_id>/…
    assertThat(c.path().value()).startsWith("coffre/" + UID + "/");
  }

  @Test
  void edl_leva_id_tipo_e_o_uid_do_chamador() {
    UploadDestination d = UploadDestination.parse("etat_de_lieux/42/murs");
    assertThat(d.area()).isEqualTo(StorageArea.EDL_FILE);
    StorageObject o = d.newObject(UID, RAND, FileType.PNG);
    assertThat(o.path().value()).isEqualTo("etat_de_lieux/42/murs/" + UID + "/" + RAND + ".png");
    assertThat(o.edlId()).isEqualTo(42L);
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "",
        " ",
        "a/b",
        "A",
        "1abc",
        "chambres/..",
        "../x",
        "/x",
        "etat_de_lieux",
        "etat_de_lieux/abc/murs",
        "etat_de_lieux/42",
        "etat_de_lieux/42/Murs",
        "etat_de_lieux/42/murs/extra",
        "etat_de_lieux/99999999999999999999/murs",
        "_incoming",
        "chambres%2f..",
        "a b"
      })
  void pastas_invalidas_sao_recusadas(String folder) {
    assertThatThrownBy(() -> UploadDestination.parse(folder))
        .isInstanceOf(InvalidObjectPathException.class);
  }

  @Test
  void pasta_longa_demais_e_recusada() {
    assertThatThrownBy(() -> UploadDestination.parse("x".repeat(40)))
        .isInstanceOf(InvalidObjectPathException.class);
  }

  @Test
  void pasta_nula_e_recusada() {
    assertThatThrownBy(() -> UploadDestination.parse(null))
        .isInstanceOf(InvalidObjectPathException.class);
  }
}
