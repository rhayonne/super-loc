package fr.habitafrance.fichier.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class StorageObjectTest {
  private static final UUID UID = UUID.fromString("11111111-2222-3333-4444-555555555555");

  @Test
  void foto_publica_pasta_uid_arquivo() {
    StorageObject o = StorageObject.parse(BucketName.PHOTOS, "chambres/" + UID + "/a.jpg");
    assertThat(o.area()).isEqualTo(StorageArea.PUBLIC_PHOTO);
    assertThat(o.isOwnedBy(UID)).isTrue();
    assertThat(o.isOwnedBy(UUID.randomUUID())).isFalse();
    assertThat(o.cacheControl()).isEqualTo("public, max-age=31536000, immutable");
    assertThat(o.isSensitive()).isFalse();
    assertThat(o.bucket()).isEqualTo(BucketName.PHOTOS);
  }

  @Test
  void assinatura_do_usuario_e_sensivel_e_sem_cache() {
    StorageObject o = StorageObject.parse(BucketName.DOCUMENTS, "signatures/" + UID + "/s.png");
    assertThat(o.area()).isEqualTo(StorageArea.SIGNATURE);
    assertThat(o.isOwnedBy(UID)).isTrue();
    assertThat(o.isSensitive()).isTrue();
    assertThat(o.isSignature()).isTrue();
    assertThat(o.cacheControl()).isEqualTo("no-store");
  }

  @Test
  void cofre_e_sensivel_e_sem_cache() {
    StorageObject o = StorageObject.parse(BucketName.DOCUMENTS, "coffre/" + UID + "/d.pdf");
    assertThat(o.area()).isEqualTo(StorageArea.COFFRE);
    assertThat(o.isOwnedBy(UID)).isTrue();
    assertThat(o.isSensitive()).isTrue();
    assertThat(o.isSignature()).isFalse();
    assertThat(o.cacheControl()).isEqualTo("no-store");
  }

  @Test
  void arquivo_de_edl_tem_id_numerico_e_dono_no_quarto_segmento() {
    StorageObject o =
        StorageObject.parse(BucketName.DOCUMENTS, "etat_de_lieux/42/murs/" + UID + "/a.jpg");
    assertThat(o.area()).isEqualTo(StorageArea.EDL_FILE);
    assertThat(o.edlId()).isEqualTo(42L);
    assertThat(o.isOwnedBy(UID)).isTrue();
    assertThat(o.isSensitive()).isFalse();
    assertThat(o.isSignature()).isFalse();
    assertThat(o.cacheControl()).isEqualTo("private, max-age=3600");
  }

  @Test
  void assinatura_copiada_para_o_edl_continua_sem_cache() {
    StorageObject o =
        StorageObject.parse(BucketName.DOCUMENTS, "etat_de_lieux/42/signatures/" + UID + "/s.png");
    assertThat(o.area()).isEqualTo(StorageArea.EDL_FILE);
    assertThat(o.isSignature()).isTrue();
    assertThat(o.isSensitive()).isTrue();
    assertThat(o.cacheControl()).isEqualTo("no-store");
  }

  @Test
  void arquivo_de_edl_sem_pasta_do_dono_nao_tem_dono() {
    StorageObject o = StorageObject.parse(BucketName.DOCUMENTS, "etat_de_lieux/42/murs/a.jpg");
    assertThat(o.isOwnedBy(UID)).isFalse();
    assertThat(o.edlId()).isEqualTo(42L);
  }

  @Test
  void edlId_so_vale_para_arquivo_de_edl() {
    StorageObject o = StorageObject.parse(BucketName.PHOTOS, "chambres/" + UID + "/a.jpg");
    assertThatThrownBy(o::edlId).isInstanceOf(IllegalStateException.class);
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "etat_de_lieux/abc/murs/x/a.jpg", // id não numérico: a RLS faria cast e estouraria 500
        "etat_de_lieux/-1/murs/x/a.jpg",
        "etat_de_lieux/1e3/murs/x/a.jpg",
        "etat_de_lieux/99999999999999999999/murs/x/a.jpg", // estoura bigint
        "etat_de_lieux/42/a.jpg",
        "etat_de_lieux/42",
        "signatures/a.png",
        "coffre/a.pdf",
        "autre/x/y.png",
        "x"
      })
  void documents_com_formato_desconhecido_sao_recusados(String raw) {
    assertThatThrownBy(() -> StorageObject.parse(BucketName.DOCUMENTS, raw))
        .isInstanceOf(InvalidObjectPathException.class);
  }

  @ParameterizedTest
  @ValueSource(strings = {"a.jpg", "chambres/a.jpg"})
  void fotos_exigem_pasta_uid_arquivo(String raw) {
    assertThatThrownBy(() -> StorageObject.parse(BucketName.PHOTOS, raw))
        .isInstanceOf(InvalidObjectPathException.class);
  }

  @Test
  void bucket_de_staging_nunca_e_objeto_de_negocio() {
    assertThatThrownBy(() -> StorageObject.parse(BucketName.INCOMING, "u/a"))
        .isInstanceOf(InvalidObjectPathException.class);
  }

  @Test
  void limites_por_area_batem_com_o_contrato() {
    assertThat(StorageArea.PUBLIC_PHOTO.maxBytes()).isEqualTo(20L * 1024 * 1024);
    assertThat(StorageArea.COFFRE.maxBytes())
        .isEqualTo(10_485_760L); // CHECK de Documents_Locataire.taille
    assertThat(StorageArea.EDL_FILE.maxBytes()).isEqualTo(10L * 1024 * 1024);
    assertThat(StorageArea.SIGNATURE.maxBytes()).isEqualTo(2L * 1024 * 1024);
    assertThat(StorageArea.PUBLIC_PHOTO.allows(FileType.WEBP)).isTrue();
    assertThat(StorageArea.PUBLIC_PHOTO.allows(FileType.PDF)).isFalse();
    assertThat(StorageArea.COFFRE.allows(FileType.PDF)).isTrue();
    assertThat(StorageArea.COFFRE.allows(FileType.WEBP)).isFalse();
    assertThat(StorageArea.SIGNATURE.allows(FileType.JPEG)).isFalse();
    assertThat(StorageArea.EDL_FILE.allows(FileType.PDF)).isFalse();
  }
}
