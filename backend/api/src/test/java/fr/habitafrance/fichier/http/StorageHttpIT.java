package fr.habitafrance.fichier.http;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.fichier.config.StorageProperties;
import fr.habitafrance.support.Api;
import fr.habitafrance.support.World;
import java.net.URI;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.HeadObjectRequest;
import software.amazon.awssdk.services.s3.model.NoSuchKeyException;
import tools.jackson.databind.JsonNode;

/**
 * Contrato HTTP dos arquivos com o banco REAL (sandbox) e o Garage REAL: o que cada pessoa PODE e,
 * sobretudo, o que NÃO PODE (testes adversos: cofre alheio, bailleur sem vínculo, documento
 * inativo, recibo forjado, conteúdo disfarçado, sessão limitada, assinaturas sem cache…).
 */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class StorageHttpIT extends StorageHttpSupport {
  @Autowired S3Client s3;
  @Autowired StorageProperties props;

  // ---- infraestrutura de cada teste -----------------------------------------------------------

  private software.amazon.awssdk.services.s3.model.HeadObjectResponse head(
      String bucket, String key) {
    return s3.headObject(HeadObjectRequest.builder().bucket(bucket).key(key).build());
  }

  /** A chave de staging é o caminho da URL assinada: {@code /incoming/<uid>/<aleatório>}. */
  private static String incomingKey(JsonNode slot) {
    String p = URI.create(slot.path("url").asString()).getPath();
    return p.substring("/incoming/".length());
  }

  private boolean exists(String bucket, String key) {
    try {
      head(bucket, key);
      return true;
    } catch (NoSuchKeyException e) {
      return false;
    }
  }

  private MockHttpServletResponse getRaw(String path, String token) throws Exception {
    return mvc.perform(MockMvcRequestBuilders.get(path).header("Authorization", "Bearer " + token))
        .andReturn()
        .getResponse();
  }

  private Api.Resp remove(String token, String bucket, String... paths) throws Exception {
    return api.delete("/storage/v1/object/" + bucket, Map.of("prefixes", List.of(paths)), token);
  }

  private Api.Resp sign(String token, String bucket, String path) throws Exception {
    return api.post(
        "/storage/v1/object/sign/" + bucket + "/" + path, Map.of("expires_in", 120), token);
  }

  // ---- 401: nenhuma rota sem JWT, nem com a sessão limitada -----------------------------------

  @Test
  void sem_jwt_todas_as_rotas_dao_401_em_json_com_a_chave_error() throws Exception {
    List<Api.Resp> rs =
        List.of(
            api.post("/storage/v1/object/upload-url", Map.of("folder", "chambres")),
            api.post("/storage/v1/object/commit", Map.of("ticket", "x")),
            api.post("/storage/v1/object/sign/documents/signatures/x/y.png", Map.of()),
            api.get("/storage/v1/object/documents/signatures/x/y.png", null),
            api.delete(
                "/storage/v1/object/photos", Map.of("prefixes", List.of("a/b/c.png")), null));
    for (Api.Resp r : rs) {
      assertThat(r.status()).as(r.raw()).isEqualTo(401);
      assertThat(r.http().getContentType()).startsWith("application/json");
      assertThat(r.body().path("error").asString()).isNotBlank();
      assertThat(r.raw()).doesNotContain("Exception", "at fr.habitafrance");
    }
  }

  @Test
  void jwt_forjado_ou_sessao_revogada_e_401() throws Exception {
    World.Actor a = world.actor("locataire", null);
    assertThat(uploadUrl(a.token() + "x", "chambres", "image/png", 10).status()).isEqualTo(401);
    assertThat(api.post("/auth/v1/logout", null, a.token()).status()).isEqualTo(204);
    assertThat(uploadUrl(a.token(), "chambres", "image/png", 10).status()).isEqualTo(401);
  }

  @Test
  void sessao_limitada_do_link_de_confirmacao_nao_envia_nem_le_arquivos() throws Exception {
    World.Actor a = world.actor("locataire", null);
    String limitada = world.newToken(a.id(), a.email(), "confirmation");
    assertThat(uploadUrl(limitada, "chambres", "image/png", 10).status()).isEqualTo(401);
    assertThat(
            getRaw("/storage/v1/object/documents/signatures/" + a.id() + "/x.png", limitada)
                .getStatus())
        .isEqualTo(401);
  }

  // ---- fotos públicas ---------------------------------------------------------------------------

  @Test
  void foto_ciclo_completo_nome_do_servidor_cache_de_1_ano_e_remocao_so_do_dono() throws Exception {
    World.Actor a = world.actor("proprietaire", null);
    World.Actor b = world.actor("proprietaire", null);

    JsonNode s = slot(a.token(), "chambres", "image/png", PNG.length);
    assertThat(s.path("bucket").asString()).isEqualTo("photos");
    String path = s.path("path").asString();
    assertThat(path).startsWith("chambres/" + a.id() + "/").endsWith(".png");
    assertThat(s.path("expires_in").asInt()).isEqualTo(300);
    assertThat(s.path("url").asString()).contains("X-Amz-Expires=300").contains("incoming");
    // antes do PUT e do commit nada existe no nome final
    assertThat(exists("photos", path)).isFalse();

    assertThat(put(s, PNG)).isEqualTo(200);
    assertThat(exists("photos", path)).as("o PUT só chega ao staging").isFalse();

    Api.Resp c = commit(a.token(), s);
    assertThat(c.status()).as(c.raw()).isEqualTo(200);
    assertThat(c.body().path("path").asString()).isEqualTo(path);
    assertThat(c.body().path("public_path").asString())
        .isEqualTo("/storage/v1/object/public/photos/" + path);
    var h = head("photos", path);
    assertThat(h.cacheControl()).isEqualTo("public, max-age=31536000, immutable");
    assertThat(h.contentType()).isEqualTo("image/png");
    assertThat(exists("incoming", incomingKey(s))).as("staging apagado").isFalse();

    // outro usuário não apaga a foto alheia (nada some) e o dono apaga
    Api.Resp negado = remove(b.token(), "photos", path);
    assertThat(negado.status()).isEqualTo(403);
    assertThat(exists("photos", path)).isTrue();
    Api.Resp ok = remove(a.token(), "photos", path);
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().get(0).path("name").asString()).isEqualTo(path);
    assertThat(exists("photos", path)).isFalse();
  }

  @Test
  void foto_nunca_cai_na_pasta_de_outro_usuario() throws Exception {
    World.Actor a = world.actor("proprietaire", null);
    World.Actor b = world.actor("proprietaire", null);
    String pa = upload(a.token(), "immeubles", "image/jpeg", JPEG);
    String pb = upload(b.token(), "immeubles", "image/jpeg", JPEG);
    assertThat(pa).contains("/" + a.id() + "/").doesNotContain(b.id().toString());
    assertThat(pb).contains("/" + b.id() + "/").doesNotContain(a.id().toString());
    remove(a.token(), "photos", pa);
    remove(b.token(), "photos", pb);
  }

  // ---- entradas hostis -------------------------------------------------------------------------

  @Test
  void pastas_hostis_sao_400_e_nunca_500() throws Exception {
    World.Actor a = world.actor("locataire", null);
    for (String f :
        new String[] {
          "../etc", "a/b", "etat_de_lieux/abc/murs", "etat_de_lieux/42", "_incoming", "", "Chambres"
        }) {
      Api.Resp r = uploadUrl(a.token(), f, "image/png", 10);
      assertThat(r.status()).as(f).isEqualTo(400);
    }
    // id gigante (estouraria o bigint da política antiga)
    assertThat(
            uploadUrl(a.token(), "etat_de_lieux/99999999999999999999/murs", "image/png", 10)
                .status())
        .isEqualTo(400);
  }

  @Test
  void tipo_e_tamanho_sao_validados_no_servidor() throws Exception {
    World.Actor a = world.actor("locataire", null);
    for (String ct : new String[] {"image/gif", "text/html", "image/svg+xml", "application/pdf"}) {
      assertThat(uploadUrl(a.token(), "chambres", ct, 10).status()).as(ct).isEqualTo(415);
    }
    assertThat(uploadUrl(a.token(), "chambres", "image/png", 20L * 1024 * 1024 + 1).status())
        .isEqualTo(413);
    assertThat(uploadUrl(a.token(), "coffre", "application/pdf", 10_485_761L).status())
        .isEqualTo(413);
    assertThat(uploadUrl(a.token(), "chambres", "image/png", 0).status()).isEqualTo(422);
    assertThat(uploadUrl(a.token(), "coffre", "image/webp", 10).status()).isEqualTo(415);
  }

  @Test
  void o_garage_recusa_o_put_que_foge_da_assinatura() throws Exception {
    World.Actor a = world.actor("locataire", null);
    JsonNode s = slot(a.token(), "chambres", "image/png", PNG.length);
    // content-type trocado, cache-control trocado, corpo maior que o declarado: tudo 403 no Garage
    assertThat(put(s, PNG, Map.of("content-type", "text/html"))).isEqualTo(403);
    assertThat(put(s, PNG, Map.of("cache-control", "public, max-age=1"))).isEqualTo(403);
    assertThat(put(s, png(PNG.length + 100))).isEqualTo(403);
    // nada chegou ao staging: o commit diz que o arquivo não foi recebido
    assertThat(commit(a.token(), s).status()).isEqualTo(409);
  }

  @Test
  void conteudo_disfarcado_e_recusado_no_commit_e_nunca_vira_publico() throws Exception {
    World.Actor a = world.actor("locataire", null);
    byte[] html = "<html><script>alert(document.cookie)</script></html>".getBytes();
    JsonNode s = slot(a.token(), "chambres", "image/png", html.length);
    assertThat(put(s, html))
        .isEqualTo(200); // o Garage só confere a assinatura do PUT, não o conteúdo
    Api.Resp c = commit(a.token(), s);
    assertThat(c.status()).isEqualTo(422);
    assertThat(c.body().path("code").asString()).isEqualTo("invalid_upload");
    assertThat(exists("photos", s.path("path").asString())).isFalse();
    // e o staging foi apagado: o mesmo recibo agora diz « não recebido »
    assertThat(commit(a.token(), s).status()).isEqualTo(409);
  }

  @Test
  void commit_repetido_e_idempotente_e_nunca_sobrescreve_o_publicado() throws Exception {
    World.Actor a = world.actor("locataire", null);
    JsonNode s = slot(a.token(), "chambres", "image/png", PNG.length);
    assertThat(put(s, PNG)).isEqualTo(200);
    assertThat(commit(a.token(), s).status()).isEqualTo(200);
    String path = s.path("path").asString();
    String etag = head("photos", path).eTag();
    // replay do PUT dentro da validade, com outro conteúdo válido: o staging muda, o publicado NÃO
    byte[] outro = png(PNG.length);
    outro[20] = 7;
    assertThat(put(s, outro)).isEqualTo(200);
    Api.Resp again = commit(a.token(), s);
    assertThat(again.status()).isEqualTo(200);
    assertThat(head("photos", path).eTag()).isEqualTo(etag);
    assertThat(exists("incoming", incomingKey(s))).isFalse();
  }

  @Test
  void recibo_de_outro_usuario_forjado_ou_lixo_nao_publica_nada() throws Exception {
    World.Actor a = world.actor("locataire", null);
    World.Actor b = world.actor("locataire", null);
    JsonNode s = slot(a.token(), "chambres", "image/png", PNG.length);
    assertThat(put(s, PNG)).isEqualTo(200);
    assertThat(commit(b.token(), s).status()).isEqualTo(403);
    String t = s.path("ticket").asString();
    Api.Resp forjado =
        api.post(
            "/storage/v1/object/commit",
            Map.of("ticket", t.substring(0, t.length() - 2) + "AA"),
            a.token());
    assertThat(forjado.status()).isEqualTo(422);
    assertThat(api.post("/storage/v1/object/commit", Map.of("ticket", "lixo"), a.token()).status())
        .isEqualTo(422);
    assertThat(exists("photos", s.path("path").asString())).isFalse();
    // o dono legítimo ainda consegue
    assertThat(commit(a.token(), s).status()).isEqualTo(200);
  }

  // ---- assinaturas -----------------------------------------------------------------------------

  @Test
  void assinatura_so_o_dono_le_sem_cache_e_sem_url_assinada() throws Exception {
    World.Actor a = world.actor("proprietaire", null);
    World.Actor b = world.actor("locataire", null);
    String path = upload(a.token(), "signatures", "image/png", PNG);
    assertThat(path).startsWith("signatures/" + a.id() + "/");
    assertThat(head("documents", path).cacheControl()).isEqualTo("no-store");

    MockHttpServletResponse dono = getRaw("/storage/v1/object/documents/" + path, a.token());
    assertThat(dono.getStatus()).isEqualTo(200);
    assertThat(dono.getContentAsByteArray()).isEqualTo(PNG);
    assertThat(dono.getHeader("Cache-Control")).isEqualTo("no-store");
    assertThat(dono.getContentType()).isEqualTo("image/png");

    // outra pessoa: 403, com corpo IDÊNTICO ao de um caminho que nem existe (sem oráculo)
    MockHttpServletResponse alheio = getRaw("/storage/v1/object/documents/" + path, b.token());
    MockHttpServletResponse inexistente =
        getRaw("/storage/v1/object/documents/signatures/" + a.id() + "/nada.png", b.token());
    assertThat(alheio.getStatus()).isEqualTo(403);
    assertThat(alheio.getContentAsString()).isEqualTo(inexistente.getContentAsString());
    assertThat(alheio.getContentAsString()).doesNotContain(path);

    // nem o dono recebe URL reutilizável de assinatura; o alheio nem descobre isso (403 antes)
    assertThat(sign(a.token(), "documents", path).body().path("code").asString())
        .isEqualTo("presign_not_allowed");
    assertThat(sign(b.token(), "documents", path).status()).isEqualTo(403);
    assertThat(remove(b.token(), "documents", path).status()).isEqualTo(403);
    assertThat(exists("documents", path)).isTrue();
    assertThat(remove(a.token(), "documents", path).status()).isEqualTo(200);
  }

  @Test
  void dono_le_o_que_nao_existe_com_404_e_assinatura_alheia_com_403() throws Exception {
    World.Actor a = world.actor("locataire", null);
    assertThat(
            getRaw("/storage/v1/object/documents/signatures/" + a.id() + "/nada.png", a.token())
                .getStatus())
        .isEqualTo(404);
    assertThat(getRaw("/storage/v1/object/outro/a/b/c.png", a.token()).getStatus()).isEqualTo(404);
    assertThat(getRaw("/storage/v1/object/incoming/x/y", a.token()).getStatus()).isEqualTo(404);
  }

  // ---- EDL: as duas partes, nunca um terceiro ---------------------------------------------------

  @Test
  void edl_as_duas_partes_enviam_e_leem_o_terceiro_nao_e_so_o_autor_apaga() throws Exception {
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", null);
    World.Actor intruso = world.actor("locataire", null);
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);
    String folder = "etat_de_lieux/" + edl + "/murs";

    // o terceiro nem consegue um URL de envio
    assertThat(uploadUrl(intruso.token(), folder, "image/jpeg", JPEG.length).status())
        .isEqualTo(403);

    String path = upload(loc.token(), folder, "image/jpeg", JPEG);
    assertThat(path).startsWith(folder + "/" + loc.id() + "/");
    assertThat(head("documents", path).cacheControl()).isEqualTo("private, max-age=3600");

    // as DUAS partes leem (fluxo e URL assinada curta); o terceiro, não
    assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
        .isEqualTo(200);
    assertThat(getRaw("/storage/v1/object/documents/" + path, loc.token()).getStatus())
        .isEqualTo(200);
    assertThat(getRaw("/storage/v1/object/documents/" + path, intruso.token()).getStatus())
        .isEqualTo(403);
    assertThat(sign(intruso.token(), "documents", path).status()).isEqualTo(403);
    Api.Resp assinada = sign(bailleur.token(), "documents", path);
    assertThat(assinada.status()).as(assinada.raw()).isEqualTo(200);
    assertThat(assinada.body().path("expires_in").asInt()).isEqualTo(120);
    HttpResponse<byte[]> viaUrl =
        http.send(
            HttpRequest.newBuilder(URI.create(assinada.body().path("signed_url").asString()))
                .GET()
                .build(),
            HttpResponse.BodyHandlers.ofByteArray());
    assertThat(viaUrl.statusCode()).isEqualTo(200);
    assertThat(viaUrl.body()).isEqualTo(JPEG);

    // a URL assinada NÃO serve outro objeto (assinatura cobre o caminho)
    String adulterada =
        assinada
            .body()
            .path("signed_url")
            .asString()
            .replace(loc.id().toString(), intruso.id().toString());
    assertThat(
            http.send(
                    HttpRequest.newBuilder(URI.create(adulterada)).GET().build(),
                    HttpResponse.BodyHandlers.discarding())
                .statusCode())
        .isEqualTo(403);

    // remoção: quem ENVIOU (documents_edl_delete: owner_id = uid), não a outra parte
    assertThat(remove(bailleur.token(), "documents", path).status()).isEqualTo(403);
    assertThat(exists("documents", path)).isTrue();
    assertThat(remove(loc.token(), "documents", path).status()).isEqualTo(200);
    assertThat(exists("documents", path)).isFalse();
  }

  @Test
  void edl_inexistente_ou_com_id_nao_numerico_nunca_vira_500() throws Exception {
    World.Actor a = world.actor("proprietaire", null);
    assertThat(uploadUrl(a.token(), "etat_de_lieux/987654321/murs", "image/png", 10).status())
        .isEqualTo(403);
    assertThat(
            getRaw(
                    "/storage/v1/object/documents/etat_de_lieux/abc/murs/" + a.id() + "/x.jpg",
                    a.token())
                .getStatus())
        .isEqualTo(400);
    assertThat(
            getRaw(
                    "/storage/v1/object/documents/etat_de_lieux/987654321/murs/"
                        + a.id()
                        + "/x.jpg",
                    a.token())
                .getStatus())
        .isEqualTo(403);
  }

  @Test
  void assinatura_copiada_no_edl_nao_recebe_url_assinada_e_vai_sem_cache() throws Exception {
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", null);
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);
    String path =
        upload(bailleur.token(), "etat_de_lieux/" + edl + "/signatures", "image/png", PNG);
    assertThat(head("documents", path).cacheControl()).isEqualTo("no-store");
    // o locataire vê (PDF do bail), em fluxo e sem cache; URL reutilizável é recusada para as duas
    // partes
    MockHttpServletResponse r = getRaw("/storage/v1/object/documents/" + path, loc.token());
    assertThat(r.getStatus()).isEqualTo(200);
    assertThat(r.getHeader("Cache-Control")).isEqualTo("no-store");
    assertThat(sign(loc.token(), "documents", path).body().path("code").asString())
        .isEqualTo("presign_not_allowed");
  }

  // ---- cofre de documentos (F1/F2) --------------------------------------------------------------

  private long coffreRow(World.Actor owner, String path, boolean actif) {
    long id =
        world
            .admin()
            .sql(
                "insert into public.\"Documents_Locataire\" (owner_id, type_code, nom_fichier, storage_path, mime, taille, actif) "
                    + "values (:o, 'piece_identite', 'cni.pdf', :p, 'application/pdf', 64, :a) returning id")
            .param("o", owner.id())
            .param("p", path)
            .param("a", actif)
            .query(Long.class)
            .single();
    return id;
  }

  @Test
  void cofre_o_dono_envia_le_e_apaga_e_um_locataire_nao_le_o_de_outro() throws Exception {
    World.Actor a = world.actor("locataire", null);
    World.Actor b = world.actor("locataire", null);
    String path = upload(a.token(), "coffre", "application/pdf", PDF);
    assertThat(path)
        .startsWith("coffre/" + a.id() + "/")
        .endsWith(".pdf"); // o CHECK documents_locataire_path_chk
    assertThat(head("documents", path).cacheControl()).isEqualTo("no-store");

    MockHttpServletResponse dono = getRaw("/storage/v1/object/documents/" + path, a.token());
    assertThat(dono.getStatus()).isEqualTo(200);
    assertThat(dono.getContentAsByteArray()).isEqualTo(PDF);
    assertThat(dono.getHeader("Cache-Control")).isEqualTo("no-store");

    // ADVERSO: outro locataire, mesmo com a linha do banco ATIVA, não lê nem apaga nem assina URL
    coffreRow(a, path, true);
    assertThat(getRaw("/storage/v1/object/documents/" + path, b.token()).getStatus())
        .isEqualTo(403);
    assertThat(remove(b.token(), "documents", path).status()).isEqualTo(403);
    assertThat(sign(b.token(), "documents", path).status()).isEqualTo(403);
    assertThat(sign(a.token(), "documents", path).body().path("code").asString())
        .isEqualTo("presign_not_allowed");
    // e ninguém grava na pasta do cofre de outro: o nome é sempre derivado do JWT
    String doB = upload(b.token(), "coffre", "application/pdf", PDF);
    assertThat(doB).startsWith("coffre/" + b.id() + "/");
    assertThat(remove(a.token(), "documents", path).status()).isEqualTo(200);
    remove(b.token(), "documents", doB);
  }

  @Test
  void cofre_bailleur_sem_vinculo_403_com_vinculo_assinado_200_documento_inativo_403()
      throws Exception {
    World.Actor loc = world.actor("locataire", null);
    World.Actor semVinculo = world.actor("proprietaire", null);
    World.Actor bailleur = world.actor("proprietaire", null);
    String path = upload(loc.token(), "coffre", "application/pdf", PDF);
    coffreRow(loc, path, true);

    assertThat(getRaw("/storage/v1/object/documents/" + path, semVinculo.token()).getStatus())
        .isEqualTo(403);

    // EDL de entrada SEM a assinatura do locataire: ainda 403 (anti-colheita, F1)
    long imm = world.immeuble(bailleur.id(), "Imm cofre");
    world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);
    assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
        .isEqualTo(403);

    // com a assinatura do locataire: o bailleur ligado lê
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);
    world
        .admin()
        .sql(
            "insert into public.signature_audit (etat_de_lieux_id, document_type, role, signer_id, document_hash) "
                + "values (:e, 'edl', 'locataire', :s, 'h')")
        .param("e", edl)
        .param("s", loc.id())
        .update();
    MockHttpServletResponse ok = getRaw("/storage/v1/object/documents/" + path, bailleur.token());
    assertThat(ok.getStatus()).isEqualTo(200);
    assertThat(ok.getContentAsByteArray()).isEqualTo(PDF);
    assertThat(ok.getHeader("Cache-Control")).isEqualTo("no-store");
    // o bailleur lê, mas NUNCA apaga nem assina URL reutilizável do cofre
    assertThat(remove(bailleur.token(), "documents", path).status()).isEqualTo(403);
    assertThat(sign(bailleur.token(), "documents", path).status()).isEqualTo(400);
    assertThat(exists("documents", path)).isTrue();

    // documento SUBSTITUÍDO (actif = false): o acesso do bailleur cai na hora
    world
        .admin()
        .sql("update public.\"Documents_Locataire\" set actif = false where storage_path = :p")
        .param("p", path)
        .update();
    assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
        .isEqualTo(403);
    // o dono continua lendo o seu (a política do dono não olha `actif`)
    assertThat(getRaw("/storage/v1/object/documents/" + path, loc.token()).getStatus())
        .isEqualTo(200);

    // fim do contrato: sortie finalisée ligada à entrada -> acesso encerrado (F1)
    world
        .admin()
        .sql("update public.\"Documents_Locataire\" set actif = true where storage_path = :p")
        .param("p", path)
        .update();
    assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
        .isEqualTo(200);
    world
        .admin()
        .sql(
            "insert into public.etat_de_lieux (proprietaire_id, locataire_id, immeuble_id, type_bail, type_edl, date_etat_lieux, situation, partie, edl_entree_id) "
                + "values (:o, :l, :i, 'individuel', 'sortie', date '2026-12-20', 'finalise', 'privative', :e)")
        .param("o", bailleur.id())
        .param("l", loc.id())
        .param("i", imm)
        .param("e", edl)
        .update();
    assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
        .isEqualTo(403);
    world
        .admin()
        .sql("delete from public.etat_de_lieux where edl_entree_id = :e")
        .param("e", edl)
        .update();
    remove(loc.token(), "documents", path);
  }

  @Test
  void cofre_candidatura_consentida_le_revogada_ou_recusada_nao() throws Exception {
    World.Actor loc = world.actor("locataire", null);
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor outro = world.actor("proprietaire", null);
    long imm = world.immeuble(bailleur.id(), "Imm candidature");
    long chambre = world.chambre(imm, "Ch");
    String path = upload(loc.token(), "coffre", "application/pdf", PDF);
    long doc = coffreRow(loc, path, true);
    long demande =
        world
            .admin()
            .sql(
                "insert into public.\"Demandes_Contact\" (locataire_id, chambre_id, immeuble_id) values (:l, :c, :i) returning id")
            .param("l", loc.id())
            .param("c", chambre)
            .param("i", imm)
            .query(Long.class)
            .single();
    try {
      // sem consentimento: ninguém lê
      assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
          .isEqualTo(403);
      world
          .admin()
          .sql(
              "insert into public.\"Candidature_Documents\" (demande_id, document_id) values (:d, :c)")
          .param("d", demande)
          .param("c", doc)
          .update();
      assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
          .isEqualTo(200);
      // outro proprietaire (não é o dono do imóvel da demanda) continua sem acesso
      assertThat(getRaw("/storage/v1/object/documents/" + path, outro.token()).getStatus())
          .isEqualTo(403);
      // candidatura recusada = corte imediato
      world
          .admin()
          .sql("update public.\"Demandes_Contact\" set statut = 'ignore' where id = :d")
          .param("d", demande)
          .update();
      assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
          .isEqualTo(403);
      world
          .admin()
          .sql("update public.\"Demandes_Contact\" set statut = 'nouveau' where id = :d")
          .param("d", demande)
          .update();
      assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
          .isEqualTo(200);
      // consentimento retirado = corte
      world
          .admin()
          .sql(
              "update public.\"Candidature_Documents\" set revoked_at = now() where demande_id = :d")
          .param("d", demande)
          .update();
      assertThat(getRaw("/storage/v1/object/documents/" + path, bailleur.token()).getStatus())
          .isEqualTo(403);
    } finally {
      world
          .admin()
          .sql("delete from public.\"Candidature_Documents\" where demande_id = :d")
          .param("d", demande)
          .update();
      world
          .admin()
          .sql("delete from public.\"Demandes_Contact\" where id = :d")
          .param("d", demande)
          .update();
      remove(loc.token(), "documents", path);
    }
  }

  // ---- CORS ------------------------------------------------------------------------------------

  @Test
  void preflight_de_delete_e_aceito_para_a_origem_do_app_e_recusado_para_outra() throws Exception {
    MockHttpServletResponse ok =
        mvc.perform(
                MockMvcRequestBuilders.options("/storage/v1/object/photos")
                    .header("Origin", "http://localhost:44785")
                    .header("Access-Control-Request-Method", "DELETE")
                    .header("Access-Control-Request-Headers", "authorization,content-type,apikey"))
            .andReturn()
            .getResponse();
    assertThat(ok.getStatus()).isEqualTo(200);
    assertThat(ok.getHeader("Access-Control-Allow-Methods")).contains("DELETE");
    assertThat(ok.getHeader("Access-Control-Allow-Origin")).isEqualTo("http://localhost:44785");
    MockHttpServletResponse ruim =
        mvc.perform(
                MockMvcRequestBuilders.options("/storage/v1/object/photos")
                    .header("Origin", "http://evil.example")
                    .header("Access-Control-Request-Method", "DELETE"))
            .andReturn()
            .getResponse();
    assertThat(ruim.getStatus()).isEqualTo(403);
    assertThat(ruim.getHeader("Access-Control-Allow-Origin")).isNull();
  }
}
