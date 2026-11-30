package fr.habitafrance.support;

import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.AccessTokenIssuer;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.repository.UuidArrays;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.DriverManagerDataSource;

/**
 * Cenário de integração: cria atores (com sessão e JWT reais), imóveis, EDL, recettes etc. como o
 * superusuário do SANDBOX e apaga tudo no {@link #close()}. SÓ em src/test: o código de produção
 * conecta apenas como {@code app_api} (sem DML). A senha vem de DB_ADMIN_PASSWORD (por nome, nunca
 * versionada).
 */
public final class World implements AutoCloseable {
  /** Hash argon2id sintético (passa o CHECK do banco; nenhuma senha o produz). */
  private static final String HASH =
      "$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g";

  public record Actor(UUID id, String email, String token, String fullName) {}

  private final JdbcClient admin;
  private final AccessTokenIssuer issuer;
  private final List<UUID> users = new ArrayList<>();
  private final List<Long> edls = new ArrayList<>();
  private final List<Long> immeubles = new ArrayList<>();
  private final List<Long> entreprises = new ArrayList<>();
  private final List<Long> recettes = new ArrayList<>();
  private final List<Long> visites = new ArrayList<>();

  public World(AccessTokenIssuer issuer) {
    String url =
        System.getenv().getOrDefault("DB_URL", "jdbc:postgresql://localhost:54422/postgres");
    DriverManagerDataSource ds =
        new DriverManagerDataSource(url, "postgres", System.getenv("DB_ADMIN_PASSWORD"));
    this.admin = JdbcClient.create(ds);
    this.issuer = issuer;
  }

  public JdbcClient admin() {
    return admin;
  }

  /** Ator ATIVO do tipo dado (locataire, proprietaire, super_admin, admin_groupe...). */
  public Actor actor(String type, Long entrepriseId) {
    return actor(type, true, entrepriseId, "Acteur " + type);
  }

  public Actor actor(String type, boolean active, Long entrepriseId, String fullName) {
    String email = "w-" + UUID.randomUUID() + "@example.fr";
    UUID id =
        admin
            .sql(
                "select app_auth.create_user(:e, :h, jsonb_build_object('full_name', cast(:n as text), "
                    + "'type_code', 'locataire'), false, true)")
            .param("e", email)
            .param("h", HASH)
            .param("n", fullName)
            .query(UUID.class)
            .single();
    users.add(id);
    admin
        .sql(
            "update public.\"Users_Client\" set type_user_id = (select id from public.\"User_Types_Reference\" "
                + "where code = :t), active = :a, entreprise_id = :ent where id = :id")
        .param("t", type)
        .param("a", active)
        .param("ent", entrepriseId)
        .param("id", id)
        .update();
    return new Actor(id, email, newToken(id, email), fullName);
  }

  /** Nova sessão (JWT) para um ator já existente. */
  public String newToken(UUID id, String email) {
    return newToken(id, email, "password");
  }

  /**
   * Sessão de uma ORIGEM dada (ex.: {@code confirmation} = a sessão LIMITADA do link de e-mail).
   */
  public String newToken(UUID id, String email, String origin) {
    UUID sid = newSessionId(id, origin);
    return issuer.issue(new UserId(id), new SessionId(sid), Email.of(email)).token().value();
  }

  /** Só a sessão (para quem emite o JWT por conta própria, ex.: token de vida curta). */
  public UUID newSessionId(UUID id, String origin) {
    byte[] refresh = new byte[32];
    new SecureRandom().nextBytes(refresh);
    return admin
        .sql("select app_auth.session_create(:u, :o, 3600, decode(:h, 'hex'), null, null)")
        .param("u", id)
        .param("o", origin)
        .param("h", HexFormat.of().formatHex(refresh))
        .query(UUID.class)
        .single();
  }

  /** Demande de contact (E9a: gera NOTIFY para o locataire e o dono do imóvel). */
  public long demande(UUID locataire, long immeubleId) {
    return admin
        .sql(
            "insert into public.\"Demandes_Contact\" (locataire_id, immeuble_id) values (:l, :i) returning id")
        .param("l", locataire)
        .param("i", immeubleId)
        .query(Long.class)
        .single();
  }

  /** Mensagem (E9a): o corpo é sensível de propósito nos testes — nunca pode aparecer no stream. */
  public long message(long demandeId, UUID sender, UUID recipient, String body) {
    return admin
        .sql(
            "insert into public.\"Messages\" (demande_id, sender_id, recipient_id, body) values (:d, :s, :r, :b) returning id")
        .param("d", demandeId)
        .param("s", sender)
        .param("r", recipient)
        .param("b", body)
        .query(Long.class)
        .single();
  }

  public long notification(UUID recipient, UUID proprietaire, String title) {
    return admin
        .sql(
            "insert into public.\"Notifications\" (proprietaire_id, recipient_id, type, title, body) "
                + "values (:p, :r, 'x', :t, 'corpo sensivel') returning id")
        .param("p", proprietaire)
        .param("r", recipient)
        .param("t", title)
        .query(Long.class)
        .single();
  }

  /** Usuário criado fora do World (ex.: via convite): entra na limpeza. */
  public void registerUser(UUID id) {
    users.add(id);
  }

  public long entreprise() {
    long id =
        admin
            .sql("insert into public.\"Entreprises\" (name) values (:n) returning id")
            .param("n", "Entreprise " + UUID.randomUUID())
            .query(Long.class)
            .single();
    entreprises.add(id);
    return id;
  }

  public long immeuble(UUID owner, String name) {
    long id =
        admin
            .sql(
                "insert into public.\"Immeubles\" (owner_id, type_id, name, address) values (:o, 1, :n, '1 rue X') returning id")
            .param("o", owner)
            .param("n", name)
            .query(Long.class)
            .single();
    immeubles.add(id);
    return id;
  }

  public long chambre(long immeubleId, String name) {
    return admin
        .sql(
            "insert into public.\"Chambres\" (immeuble_id, room_name) values (:i, :n) returning id")
        .param("i", immeubleId)
        .param("n", name)
        .query(Long.class)
        .single();
  }

  public long edl(
      UUID owner, UUID locataire, long immeubleId, Long chambreId, String partie, Long entreprise) {
    long id =
        admin
            .sql(
                "insert into public.etat_de_lieux (proprietaire_id, locataire_id, immeuble_id, chambre_id, "
                    + "type_bail, type_edl, date_etat_lieux, situation, partie, entreprise_id, montant, "
                    + "bail_proprietaire_signature_url, bail_locataire_signature_url) "
                    + "values (:o, :l, :i, :c, 'individuel', 'entree', date '2026-12-01', 'en_cours', :p, :e, 450.00, "
                    + "null, null) returning id")
            .param("o", owner)
            .param("l", locataire)
            .param("i", immeubleId)
            .param("c", chambreId)
            .param("p", partie)
            .param("e", entreprise)
            .query(Long.class)
            .single();
    edls.add(id);
    return id;
  }

  public void signBail(long edlId, boolean proprietaire, boolean locataire) {
    admin
        .sql(
            "update public.etat_de_lieux set bail_proprietaire_signature_url = case when :p then 'doc:p.png' end, "
                + "bail_locataire_signature_url = case when :l then 'doc:l.png' end where id = :id")
        .param("p", proprietaire)
        .param("l", locataire)
        .param("id", edlId)
        .update();
  }

  public void preneur(long edlId, UUID locataire) {
    admin
        .sql(
            "insert into public.etat_de_lieux_preneurs (etat_de_lieux_id, locataire_id, nom) values (:e, :l, 'Preneur')")
        .param("e", edlId)
        .param("l", locataire)
        .update();
  }

  public long recette(
      UUID owner,
      UUID locataire,
      Long edlId,
      long immeubleId,
      Long chambreId,
      String statut,
      String notes,
      String montant,
      String montantRecu) {
    long id =
        admin
            .sql(
                "insert into public.\"Recettes\" (owner_id, locataire_id, etat_de_lieux_id, immeuble_id, chambre_id, "
                    + "montant, montant_recu, date_echeance, statut, sens, notes) values (:o, :l, :e, :i, :c, "
                    + "cast(:m as numeric), cast(:r as numeric), date '2026-12-05', :s, 'recevoir', :n) returning id")
            .param("o", owner)
            .param("l", locataire)
            .param("e", edlId)
            .param("i", immeubleId)
            .param("c", chambreId)
            .param("m", montant)
            .param("r", montantRecu)
            .param("s", statut)
            .param("n", notes)
            .query(Long.class)
            .single();
    recettes.add(id);
    return id;
  }

  public long visite(UUID owner, UUID locataire, String inviteEmail, String notes) {
    long id =
        admin
            .sql(
                "insert into public.\"Visites\" (owner_id, type_visite, nom_visiteur, invite_email, invite_nom, "
                    + "locataire_id, heure_debut, heure_fin, notes) values (:o, 'visite_entree', 'Visiteur', :ie, :in, :l, "
                    + "timestamptz '2026-12-10 10:00+00', timestamptz '2026-12-10 11:00+00', :n) returning id")
            .param("o", owner)
            .param("ie", inviteEmail)
            .param("in", "Invité")
            .param("l", locataire)
            .param("n", notes)
            .query(Long.class)
            .single();
    visites.add(id);
    return id;
  }

  public void setPlatformEmails(String newAccounts, String support) {
    admin
        .sql(
            "update public.\"Platform_Settings\" set email_nouveaux_comptes = :a, email_support = :s")
        .param("a", newAccounts)
        .param("s", support)
        .update();
  }

  @Override
  public void close() {
    String u = UuidArrays.literal(users);
    admin
        .sql("delete from public.signature_audit where signer_id = any(cast(:u as uuid[]))")
        .param("u", u)
        .update();
    admin
        .sql("delete from public.connection_logs where user_id = any(cast(:u as uuid[]))")
        .param("u", u)
        .update();
    for (long r : recettes) {
      admin
          .sql("delete from public.\"Recettes_Email_Quittance\" where recette_id = :r")
          .param("r", r)
          .update();
      admin.sql("delete from public.\"Recettes\" where id = :r").param("r", r).update();
    }
    for (long v : visites) {
      admin.sql("delete from public.\"Visites\" where id = :v").param("v", v).update();
    }
    for (long e : edls) {
      admin
          .sql("delete from public.signature_audit where etat_de_lieux_id = :e")
          .param("e", e)
          .update();
      admin
          .sql("delete from public.etat_de_lieux_preneurs where etat_de_lieux_id = :e")
          .param("e", e)
          .update();
    }
    admin
        .sql(
            "delete from public.\"Notifications\" where recipient_id = any(cast(:u as uuid[])) or proprietaire_id = any(cast(:u as uuid[]))")
        .param("u", u)
        .update();
    for (long e : edls) {
      admin.sql("delete from public.etat_de_lieux where id = :e").param("e", e).update();
    }
    for (long i : immeubles) {
      admin.sql("delete from public.\"Chambres\" where immeuble_id = :i").param("i", i).update();
      admin.sql("delete from public.\"Immeubles\" where id = :i").param("i", i).update();
    }
    // o banco recusa apagar um super_admin: rebaixa antes (fixture de teste)
    admin
        .sql(
            "update public.\"Users_Client\" set type_user_id = (select id from public.\"User_Types_Reference\" "
                + "where code = 'locataire') where id = any(cast(:u as uuid[]))")
        .param("u", u)
        .update();
    admin
        .sql(
            "update public.\"Users_Client\" set invited_by_proprietaire_id = null where id = any(cast(:u as uuid[]))")
        .param("u", u)
        .update();
    for (UUID id : users) {
      admin.sql("select app_auth.user_delete(:id)").param("id", id).query().listOfRows();
    }
    for (long en : entreprises) {
      admin.sql("delete from public.\"Entreprises\" where id = :e").param("e", en).update();
    }
    admin
        .sql(
            "update public.\"Platform_Settings\" set email_nouveaux_comptes = null, email_support = null")
        .update();
  }
}
