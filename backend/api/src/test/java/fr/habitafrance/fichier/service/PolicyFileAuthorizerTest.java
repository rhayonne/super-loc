package fr.habitafrance.fichier.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.repository.FileAccessRepository;
import fr.habitafrance.shared.error.ApiException;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

/**
 * Tabela política -> regra. As 11 políticas de {@code storage.objects} (documents_coffre_*,
 * documents_edl_*, documents_sig_all, photos_*) viram aqui uma regra por área e ação.
 */
@ExtendWith(MockitoExtension.class)
class PolicyFileAuthorizerTest {
  @Mock FileAccessRepository access;

  private final UserId me = new UserId(UUID.randomUUID());
  private final UserId other = new UserId(UUID.randomUUID());

  private PolicyFileAuthorizer authorizer() {
    return new PolicyFileAuthorizer(PolicyFileAuthorizer.defaultPolicies(access));
  }

  private StorageObject photo(UserId owner) {
    return StorageObject.parse(BucketName.PHOTOS, "chambres/" + owner + "/a.jpg");
  }

  private StorageObject sig(UserId owner) {
    return StorageObject.parse(BucketName.DOCUMENTS, "signatures/" + owner + "/a.png");
  }

  private StorageObject coffre(UserId owner) {
    return StorageObject.parse(BucketName.DOCUMENTS, "coffre/" + owner + "/a.pdf");
  }

  private StorageObject edl(long id, UserId owner) {
    return StorageObject.parse(
        BucketName.DOCUMENTS, "etat_de_lieux/" + id + "/murs/" + owner + "/a.jpg");
  }

  private static void denied(Runnable r) {
    assertThatThrownBy(r::run)
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(403);
              assertThat(e.getMessage()).isEqualTo(PolicyFileAuthorizer.DENIED_MESSAGE);
            });
  }

  // ---- photos_auth_insert / photos_owner_delete / photos_owner_select
  // ------------------------------

  @Test
  void foto_escrita_e_remocao_so_na_propria_pasta() {
    assertThatCode(() -> authorizer().requireWrite(me, photo(me))).doesNotThrowAnyException();
    assertThatCode(() -> authorizer().requireDelete(me, photo(me))).doesNotThrowAnyException();
    denied(() -> authorizer().requireWrite(me, photo(other)));
    denied(() -> authorizer().requireDelete(me, photo(other)));
    verifyNoInteractions(access);
  }

  @Test
  void foto_publica_pode_ser_lida_por_qualquer_autenticado() {
    assertThatCode(() -> authorizer().requireRead(me, photo(other))).doesNotThrowAnyException();
  }

  // ---- documents_sig_all
  // -------------------------------------------------------------------------

  @Test
  void assinatura_so_o_dono_em_tudo() {
    assertThatCode(() -> authorizer().requireWrite(me, sig(me))).doesNotThrowAnyException();
    assertThatCode(() -> authorizer().requireRead(me, sig(me))).doesNotThrowAnyException();
    assertThatCode(() -> authorizer().requireDelete(me, sig(me))).doesNotThrowAnyException();
    denied(() -> authorizer().requireWrite(me, sig(other)));
    denied(() -> authorizer().requireRead(me, sig(other)));
    denied(() -> authorizer().requireDelete(me, sig(other)));
    verifyNoInteractions(access);
  }

  // ---- documents_edl_insert / _select / _update / _delete
  // ------------------------------------------

  @Test
  void edl_escrita_e_leitura_exigem_can_access_edl() {
    when(access.canAccessEdl(me.value(), 42)).thenReturn(true);
    assertThatCode(() -> authorizer().requireWrite(me, edl(42, other))).doesNotThrowAnyException();
    assertThatCode(() -> authorizer().requireRead(me, edl(42, other))).doesNotThrowAnyException();
  }

  @Test
  void edl_sem_acesso_e_negado_e_nao_distingue_o_motivo() {
    when(access.canAccessEdl(me.value(), 42)).thenReturn(false);
    denied(() -> authorizer().requireWrite(me, edl(42, me)));
    denied(() -> authorizer().requireRead(me, edl(42, me)));
    denied(() -> authorizer().requireDelete(me, edl(42, me)));
  }

  @Test
  void edl_remocao_exige_acesso_E_ser_quem_enviou() {
    when(access.canAccessEdl(me.value(), 42)).thenReturn(true);
    assertThatCode(() -> authorizer().requireDelete(me, edl(42, me))).doesNotThrowAnyException();
    // a outra parte do contrato vê o arquivo, mas NÃO o apaga (documents_edl_delete: owner_id =
    // uid)
    denied(() -> authorizer().requireDelete(me, edl(42, other)));
  }

  @Test
  void edl_sem_pasta_do_dono_ninguem_apaga() {
    when(access.canAccessEdl(me.value(), 42)).thenReturn(true);
    StorageObject semDono =
        StorageObject.parse(BucketName.DOCUMENTS, "etat_de_lieux/42/murs/a.jpg");
    denied(() -> authorizer().requireDelete(me, semDono));
  }

  @Test
  void edl_dono_sem_acesso_continua_negado_sem_consultar_o_dono_primeiro() {
    when(access.canAccessEdl(me.value(), 7)).thenReturn(false);
    denied(() -> authorizer().requireDelete(me, edl(7, me)));
  }

  // ---- documents_coffre_owner / _proprietaire_select / _candidature_select
  // -------------------------

  @Test
  void cofre_dono_escreve_le_e_apaga_sem_consultar_o_banco() {
    assertThatCode(() -> authorizer().requireWrite(me, coffre(me))).doesNotThrowAnyException();
    assertThatCode(() -> authorizer().requireRead(me, coffre(me))).doesNotThrowAnyException();
    assertThatCode(() -> authorizer().requireDelete(me, coffre(me))).doesNotThrowAnyException();
    verify(access, never()).coffreDocumentReadable(me.value(), "x");
    verifyNoInteractions(access);
  }

  @Test
  void cofre_de_outro_so_se_o_banco_diz_que_o_documento_e_legivel() {
    StorageObject doc = coffre(other);
    when(access.coffreDocumentReadable(me.value(), doc.path().value())).thenReturn(true);
    assertThatCode(() -> authorizer().requireRead(me, doc)).doesNotThrowAnyException();
  }

  @Test
  void cofre_de_outro_sem_vinculo_ou_inativo_e_negado() {
    StorageObject doc = coffre(other);
    when(access.coffreDocumentReadable(me.value(), doc.path().value())).thenReturn(false);
    denied(() -> authorizer().requireRead(me, doc));
  }

  @Test
  void cofre_de_outro_nunca_escreve_nem_apaga_mesmo_sendo_bailleur_ligado() {
    StorageObject doc = coffre(other);
    denied(() -> authorizer().requireWrite(me, doc));
    denied(() -> authorizer().requireDelete(me, doc));
    verify(access, never()).coffreDocumentReadable(me.value(), doc.path().value());
  }

  // ---- falha fechada
  // -------------------------------------------------------------------------------

  @Test
  void area_sem_politica_e_negada() {
    PolicyFileAuthorizer vazio = new PolicyFileAuthorizer(List.of());
    denied(() -> vazio.requireRead(me, photo(me)));
    denied(() -> vazio.requireWrite(me, photo(me)));
    denied(() -> vazio.requireDelete(me, photo(me)));
    verifyNoInteractions(access);
  }
}
