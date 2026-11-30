package fr.habitafrance.invitation.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.AccountCommands;
import fr.habitafrance.auth.service.ActivationStatus;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.edl.service.EdlAccess;
import fr.habitafrance.invitation.model.CreateInvitation;
import fr.habitafrance.invitation.model.InviteCommand;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendCommand;
import fr.habitafrance.invitation.model.ResendInvitation;
import fr.habitafrance.invitation.model.TestMailReport;
import fr.habitafrance.invitation.model.TestMailRequest;
import fr.habitafrance.invitation.repository.InvitationRepository;
import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import fr.habitafrance.shared.ratelimit.Throttle;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.support.Pessoas;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.Set;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

class InviteLocataireServiceTest {
  private final CallerResolver callers = mock(CallerResolver.class);
  private final InvitationService invitations = mock(InvitationService.class);
  private final ProfilRepository profils = mock(ProfilRepository.class);
  private final ActivationStatus activation = mock(ActivationStatus.class);
  private final InvitationRepository repo = mock(InvitationRepository.class);
  private final EdlAccess edls = mock(EdlAccess.class);
  private final AccountCommands accounts = mock(AccountCommands.class);
  private final MailSender mail = mock(MailSender.class);
  private final AuthenticatedPrincipal who =
      new AuthenticatedPrincipal(UUID.randomUUID(), UUID.randomUUID());
  private final Clock relogio = Clock.fixed(Instant.parse("2026-11-30T10:00:00Z"), ZoneOffset.UTC);
  private final AppProperties app =
      new AppProperties("https://app.habitafrance.fr", List.of(), null, false, null);

  private DefaultInviteLocataireService service(Appelant caller) {
    when(callers.resolve(who)).thenReturn(caller);
    when(mail.send(any())).thenReturn(true);
    return new DefaultInviteLocataireService(
        callers,
        new InvitationPolicy(),
        invitations,
        profils,
        activation,
        repo,
        edls,
        accounts,
        mail,
        new InvitationMailComposer(),
        new LinkFactory(app),
        new Throttle(new InMemoryRateLimiter(relogio, 100)),
        relogio,
        new RateLimitProperties(30, 150, 30, 1000, 30, 10));
  }

  private CreateInvitation criar(Optional<UserId> emNome) {
    return new CreateInvitation(
        "Léa Martin",
        "lea@example.fr",
        Optional.of("+33612345678"),
        Optional.of("1999-01-02"),
        emNome,
        Optional.of("Résidence <b>S</b>"),
        Optional.of("Ch 3"),
        Optional.of("2026-12-01"),
        Optional.of("x@evil.fr"),
        Optional.empty());
  }

  private static Appelant gestor(TypeCompte t, String nome) {
    UserId id = Pessoas.novoId();
    return new Appelant(
        id,
        id + "@example.fr",
        Optional.of(
            new Profil(
                id,
                id + "@example.fr",
                nome,
                "",
                true,
                OptionalLong.of(5),
                t,
                Optional.empty(),
                Optional.empty())));
  }

  @Test
  void create_liga_a_conta_ao_chamador_marca_enviado_e_nao_confia_no_corpo() {
    Appelant prop = gestor(TypeCompte.PROPRIETAIRE, "Mme <i>Dupont</i>");
    UserId novo = Pessoas.novoId();
    when(invitations.invite(any())).thenReturn(new InviteResult(novo, true));
    InviteResult r = service(prop).create(who, criar(Optional.of(Pessoas.novoId())));
    assertThat(r.userId()).isEqualTo(novo);
    ArgumentCaptor<InviteCommand> cap = ArgumentCaptor.forClass(InviteCommand.class);
    verify(invitations).invite(cap.capture());
    InviteCommand c = cap.getValue();
    // proprietaire NÃO convida em nome de outro: o 'proprietaireId' do corpo é ignorado
    assertThat(c.invitedBy()).isEqualTo(prop.id());
    assertThat(c.invitedByName()).isEqualTo("Mme iDupont/i");
    assertThat(c.invitedByRole()).isEqualTo("proprietaire");
    assertThat(c.bailleurNom()).isEqualTo("Mme iDupont/i");
    assertThat(c.immeubleNom()).contains("Résidence bS/b");
    assertThat(c.phone()).contains("+33612345678");
    verify(repo).setInviter(novo, prop.id());
    verify(repo).markSent(novo);
  }

  @Test
  void super_admin_pode_convidar_em_nome_de_um_bailleur_e_o_e_mail_cita_o_bailleur() {
    Appelant sa = gestor(TypeCompte.SUPER_ADMIN, "Admin");
    UserId bailleur = Pessoas.novoId();
    when(profils.find(bailleur))
        .thenReturn(Optional.of(Pessoas.profil(bailleur, TypeCompte.PROPRIETAIRE, true, null)));
    UserId novo = Pessoas.novoId();
    when(invitations.invite(any())).thenReturn(new InviteResult(novo, false));
    service(sa).create(who, criar(Optional.of(bailleur)));
    ArgumentCaptor<InviteCommand> cap = ArgumentCaptor.forClass(InviteCommand.class);
    verify(invitations).invite(cap.capture());
    assertThat(cap.getValue().invitedBy()).isEqualTo(sa.id());
    assertThat(cap.getValue().bailleurNom()).startsWith("Nom ");
    verify(repo).setInviter(novo, bailleur);
    verify(repo, never()).markSent(any());
  }

  @Test
  void create_recusado_para_locatario_inativo_e_sem_perfil_e_nada_e_criado() {
    for (Appelant a :
        List.of(
            Pessoas.appelant(TypeCompte.LOCATAIRE, true, null),
            Pessoas.appelant(TypeCompte.PROPRIETAIRE, false, null),
            Pessoas.semPerfil())) {
      assertThatThrownBy(() -> service(a).create(who, criar(Optional.empty())))
          .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    }
    verify(invitations, never()).invite(any());
  }

  @Test
  void create_valida_obrigatorios_e_traduz_os_erros_para_400_com_as_mensagens_do_app() {
    Appelant prop = gestor(TypeCompte.PROPRIETAIRE, "M");
    DefaultInviteLocataireService s = service(prop);
    assertThatThrownBy(
            () ->
                s.create(
                    who,
                    new CreateInvitation(
                        " ",
                        "a@b.fr",
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(400);
              assertThat(e.getMessage()).isEqualTo("fullName et email sont obligatoires.");
            });
    assertThatThrownBy(
            () ->
                s.create(
                    who,
                    new CreateInvitation(
                        null,
                        "a@b.fr",
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
    assertThatThrownBy(
            () ->
                s.create(
                    who,
                    new CreateInvitation(
                        "N",
                        null,
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));

    org.mockito.Mockito.doThrow(new ApiException(ErrorCode.USER_ALREADY_EXISTS))
        .when(invitations)
        .invite(any());
    assertThatThrownBy(() -> s.create(who, criar(Optional.empty())))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(400);
              assertThat(e.getMessage()).isEqualTo("Un compte avec cet e-mail existe déjà.");
            });
    org.mockito.Mockito.doThrow(new ApiException(ErrorCode.EMAIL_ADDRESS_INVALID))
        .when(invitations)
        .invite(any());
    assertThatThrownBy(() -> s.create(who, criar(Optional.empty())))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.getMessage()).isEqualTo("Création du compte impossible."));
    verify(repo, never()).setInviter(any(), any());
  }

  @Test
  void resend_pendente_envia_lembrete_com_o_bailleur_que_convidou() {
    Appelant prop = gestor(TypeCompte.PROPRIETAIRE, "Chamador");
    UserId alvoId = Pessoas.novoId();
    Profil alvo =
        new Profil(
            alvoId,
            "l@example.fr",
            "Léa",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.LOCATAIRE,
            Optional.of(prop.id()),
            Optional.empty());
    when(profils.find(alvoId)).thenReturn(Optional.of(alvo));
    when(profils.find(prop.id())).thenReturn(prop.profil());
    when(activation.pending(List.of(alvoId))).thenReturn(Set.of(alvoId));
    when(invitations.resend(any())).thenReturn(new InviteResult(alvoId, true));
    InviteResult r =
        service(prop)
            .resend(
                who,
                new ResendInvitation(
                    alvoId,
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.of("atacante@evil.fr"),
                    Optional.empty()));
    assertThat(r.emailSent()).isTrue();
    ArgumentCaptor<ResendCommand> cap = ArgumentCaptor.forClass(ResendCommand.class);
    verify(invitations).resend(cap.capture());
    assertThat(cap.getValue().target()).isEqualTo(alvoId);
    assertThat(cap.getValue().invitedByName()).isEqualTo("Chamador");
    verify(invitations, never()).reset(any());
    verify(repo).markSent(alvoId);
  }

  @Test
  void resend_de_conta_ativada_por_super_admin_vira_redefinicao() {
    Appelant sa = gestor(TypeCompte.SUPER_ADMIN, "Admin");
    UserId alvoId = Pessoas.novoId();
    when(profils.find(alvoId))
        .thenReturn(Optional.of(Pessoas.profil(alvoId, TypeCompte.PROPRIETAIRE, true, null)));
    when(activation.pending(List.of(alvoId))).thenReturn(Set.of());
    when(invitations.reset(any())).thenReturn(new InviteResult(alvoId, false));
    service(sa)
        .resend(
            who,
            new ResendInvitation(
                alvoId,
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    verify(invitations).reset(any());
    verify(invitations, never()).resend(any());
    verify(repo, never()).markSent(any());
  }

  @Test
  void resend_sem_autoridade_403_e_alvo_inexistente_404() {
    Appelant prop = gestor(TypeCompte.PROPRIETAIRE, "P");
    UserId alheio = Pessoas.novoId();
    when(profils.find(alheio))
        .thenReturn(Optional.of(Pessoas.profil(alheio, TypeCompte.LOCATAIRE, true, null)));
    when(activation.pending(List.of(alheio))).thenReturn(Set.of(alheio));
    ResendInvitation pedido =
        new ResendInvitation(
            alheio,
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty());
    assertThatThrownBy(() -> service(prop).resend(who, pedido))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    UserId fantasma = Pessoas.novoId();
    when(profils.find(fantasma)).thenReturn(Optional.empty());
    assertThatThrownBy(
            () ->
                service(prop)
                    .resend(
                        who,
                        new ResendInvitation(
                            fantasma,
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
    verify(invitations, never()).resend(any());
    verify(invitations, never()).reset(any());
  }

  @Test
  void delete_so_convite_pendente_sem_contrato_e_com_autoridade() {
    Appelant prop = gestor(TypeCompte.PROPRIETAIRE, "P");
    UserId alvoId = Pessoas.novoId();
    Profil alvo =
        new Profil(
            alvoId,
            "l@example.fr",
            "L",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.LOCATAIRE,
            Optional.of(prop.id()),
            Optional.empty());
    when(profils.find(alvoId)).thenReturn(Optional.of(alvo));
    when(activation.pending(List.of(alvoId))).thenReturn(Set.of(alvoId));
    when(edls.contractCountOf(alvoId)).thenReturn(0L);
    service(prop).delete(who, alvoId);
    verify(accounts).delete(any(), any(), any());

    // ativada
    when(activation.pending(List.of(alvoId))).thenReturn(Set.of());
    assertThatThrownBy(() -> service(prop).delete(who, alvoId))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.getMessage()).contains("déjà activé"));
    // com contrato
    when(activation.pending(List.of(alvoId))).thenReturn(Set.of(alvoId));
    when(edls.contractCountOf(alvoId)).thenReturn(1L);
    assertThatThrownBy(() -> service(prop).delete(who, alvoId))
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.getMessage()).contains("contrats"));
    // sem autoridade: NÃO revela o estado do alvo (403 antes de ativado/contrato)
    UserId outro = Pessoas.novoId();
    when(profils.find(outro))
        .thenReturn(Optional.of(Pessoas.profil(outro, TypeCompte.LOCATAIRE, true, null)));
    assertThatThrownBy(() -> service(prop).delete(who, outro))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    // inexistente
    UserId fantasma = Pessoas.novoId();
    when(profils.find(fantasma)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service(prop).delete(who, fantasma))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
    verify(accounts, org.mockito.Mockito.times(1)).delete(any(), any(), any());
  }

  @Test
  void modo_test_so_super_admin_nao_cria_conta_e_o_link_e_a_raiz_do_app() {
    Appelant sa = gestor(TypeCompte.SUPER_ADMIN, "Admin");
    TestMailReport r =
        service(sa)
            .sendTest(
                who,
                new TestMailRequest(
                    Optional.of("t@example.fr"),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.of("reset"),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty()));
    assertThat(r.ok()).isTrue();
    assertThat(r.emailType()).isEqualTo("reset");
    assertThat(r.activationLink()).isEqualTo("https://app.habitafrance.fr/");
    assertThat(r.requestedBy()).isEqualTo(sa.email());
    assertThat(r.subject()).startsWith("Réinitialisation");
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    assertThat(cap.getValue().text()).doesNotContain("ott=");
    verify(invitations, never()).invite(any());

    TestMailReport ok2 =
        service(sa)
            .sendTest(
                who,
                new TestMailRequest(
                    Optional.of("t@example.fr"),
                    Optional.of("dest@example.fr"),
                    Optional.of("Nom"),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty()));
    assertThat(ok2.recipient()).isEqualTo("dest@example.fr");
    assertThat(ok2.emailType()).isEqualTo("invite");

    when(mail.send(any())).thenReturn(false);
    DefaultInviteLocataireService s = service(sa);
    when(mail.send(any())).thenReturn(false);
    assertThat(
            s.sendTest(
                    who,
                    new TestMailRequest(
                        Optional.of("t@example.fr"),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty()))
                .smtpError())
        .isPresent();
  }

  @Test
  void modo_test_recusado_a_todos_menos_super_admin_e_exige_e_mail_valido() {
    for (TypeCompte t :
        new TypeCompte[] {TypeCompte.PROPRIETAIRE, TypeCompte.ADMIN_GROUPE, TypeCompte.LOCATAIRE}) {
      assertThatThrownBy(
              () ->
                  service(gestor(t, "X"))
                      .sendTest(
                          who,
                          new TestMailRequest(
                              Optional.of("t@example.fr"),
                              Optional.empty(),
                              Optional.empty(),
                              Optional.empty(),
                              Optional.empty(),
                              Optional.empty(),
                              Optional.empty(),
                              Optional.empty())))
          .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    }
    verify(mail, never()).send(any());
    Appelant sa = gestor(TypeCompte.SUPER_ADMIN, "A");
    assertThatThrownBy(
            () ->
                service(sa)
                    .sendTest(
                        who,
                        new TestMailRequest(
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
  }
}
