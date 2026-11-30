package fr.habitafrance.architecture;

import static com.tngtech.archunit.core.domain.JavaClass.Predicates.resideInAnyPackage;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.classes;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;
import static com.tngtech.archunit.library.dependencies.SlicesRuleDefinition.slices;

import com.tngtech.archunit.core.importer.ImportOption;
import com.tngtech.archunit.junit.AnalyzeClasses;
import com.tngtech.archunit.junit.ArchTest;
import com.tngtech.archunit.lang.ArchRule;
import com.tngtech.archunit.library.Architectures;
import com.tngtech.archunit.library.GeneralCodingRules;

/**
 * Regras de arquitetura que FAZEM O BUILD FALHAR (mvn verify). Ver docs/PATTERNS_BACKEND.md.
 *
 * <p>Uma só direção de dependência: controller -> service -> repository. Pacote por funcionalidade
 * (auth, invitation, ...) + shared; sem ciclos; sem injeção por campo; sem System.out.
 */
@AnalyzeClasses(packages = "fr.habitafrance", importOptions = ImportOption.DoNotIncludeTests.class)
class ArchitectureTest {

  @ArchTest
  static final ArchRule camadas_controller_service_repository =
      Architectures.layeredArchitecture()
          .consideringOnlyDependenciesInLayers()
          .layer("Controller")
          .definedBy("..controller..")
          .layer("Service")
          .definedBy("..service..")
          .layer("Repository")
          .definedBy("..repository..")
          .whereLayer("Controller")
          .mayNotBeAccessedByAnyLayer()
          .whereLayer("Service")
          .mayOnlyBeAccessedByLayers("Controller", "Service")
          .whereLayer("Repository")
          .mayOnlyBeAccessedByLayers("Service");

  @ArchTest
  static final ArchRule controller_nunca_chama_repository =
      noClasses()
          .that()
          .resideInAPackage("..controller..")
          .should()
          .dependOnClassesThat()
          .resideInAPackage("..repository..")
          .allowEmptyShould(true);

  @ArchTest
  static final ArchRule seguranca_e_shared_nao_tocam_repository =
      noClasses()
          .that()
          .resideInAnyPackage("..security..", "fr.habitafrance.shared..")
          .and()
          .resideOutsideOfPackage("..repository..")
          .should()
          .dependOnClassesThat()
          .resideInAPackage("..repository..")
          .allowEmptyShould(true);

  @ArchTest
  static final ArchRule funcionalidades_sem_ciclos =
      slices().matching("fr.habitafrance.(*)..").should().beFreeOfCycles();

  @ArchTest
  static final ArchRule shared_nao_depende_de_funcionalidades =
      noClasses()
          .that()
          .resideInAPackage("fr.habitafrance.shared..")
          .should()
          .dependOnClassesThat(
              resideInAnyPackage(
                  "fr.habitafrance.auth..",
                  "fr.habitafrance.invitation..",
                  "fr.habitafrance.compte..",
                  "fr.habitafrance.edl..",
                  "fr.habitafrance.audit..",
                  "fr.habitafrance.notification..",
                  "fr.habitafrance.fichier..",
                  "fr.habitafrance.temps_reel..",
                  "fr.habitafrance.planification.."))
          .allowEmptyShould(true);

  @ArchTest
  static final ArchRule dto_nao_expoe_modelo_nem_repository =
      noClasses()
          .that()
          .resideInAPackage("..dto..")
          .should()
          .dependOnClassesThat()
          .resideInAnyPackage("..model..", "..repository..", "..service..")
          .allowEmptyShould(true);

  @ArchTest
  static final ArchRule modelo_e_dominio_puro =
      classes()
          .that()
          .resideInAPackage("..model..")
          .should()
          .onlyDependOnClassesThat()
          .resideInAnyPackage("java..", "..model..")
          .allowEmptyShould(true);

  @ArchTest
  static final ArchRule service_nao_conhece_http =
      noClasses()
          .that()
          .resideInAPackage("..service..")
          .should()
          .dependOnClassesThat()
          .resideInAnyPackage(
              "jakarta.servlet..", "org.springframework.web..", "org.springframework.http..")
          .allowEmptyShould(true);

  @ArchTest
  static final ArchRule jdbc_so_no_repository_ou_config =
      noClasses()
          .that()
          .resideOutsideOfPackages("..repository..", "..config..")
          .should()
          .dependOnClassesThat()
          .resideInAnyPackage("java.sql..", "javax.sql..", "org.springframework.jdbc..")
          .allowEmptyShould(true);

  /** E8a: o SDK do S3 só existe na borda de infraestrutura (porta FileStore) e na configuração. */
  @ArchTest
  static final ArchRule sdk_s3_so_no_repository_ou_config =
      noClasses()
          .that()
          .resideOutsideOfPackages("..repository..", "..config..")
          .should()
          .dependOnClassesThat()
          .resideInAnyPackage("software.amazon..")
          .allowEmptyShould(true);

  /** E8a: a autorização de arquivos vive no serviço; o controller não conhece o armazenamento. */
  @ArchTest
  static final ArchRule controller_de_arquivos_nao_conhece_o_armazenamento =
      noClasses()
          .that()
          .resideInAPackage("fr.habitafrance.fichier.controller..")
          .should()
          .dependOnClassesThat()
          .resideInAnyPackage("software.amazon..", "fr.habitafrance.fichier.repository..")
          .allowEmptyShould(true);

  /** E9a: o driver do Postgres (LISTEN/NOTIFY) só existe na borda de dados e na configuração. */
  @ArchTest
  static final ArchRule driver_postgres_so_no_repository_ou_config =
      noClasses()
          .that()
          .resideOutsideOfPackages("..repository..", "..config..")
          .should()
          .dependOnClassesThat()
          .resideInAnyPackage("org.postgresql..")
          .allowEmptyShould(true);

  /**
   * E9a: o tempo real só conhece o que é compartilhado (o principal do JWT), nenhuma outra
   * funcionalidade.
   */
  @ArchTest
  static final ArchRule temps_reel_independente_das_outras_funcionalidades =
      noClasses()
          .that()
          .resideInAPackage("fr.habitafrance.temps_reel..")
          .should()
          .dependOnClassesThat(
              resideInAnyPackage(
                  "fr.habitafrance.auth..",
                  "fr.habitafrance.invitation..",
                  "fr.habitafrance.compte..",
                  "fr.habitafrance.edl..",
                  "fr.habitafrance.audit..",
                  "fr.habitafrance.notification..",
                  "fr.habitafrance.fichier..",
                  "fr.habitafrance.planification.."))
          .allowEmptyShould(true);

  /**
   * E9a: a thread do barramento nunca bloqueia; escrever no cliente é só do {@code ConnectionPump}.
   */
  @ArchTest
  static final ArchRule barramento_nao_conhece_http =
      noClasses()
          .that()
          .resideInAPackage("fr.habitafrance.temps_reel.model..")
          .or()
          .resideInAPackage("fr.habitafrance.temps_reel.service..")
          .should()
          .dependOnClassesThat()
          .resideInAnyPackage(
              "jakarta.servlet..", "org.springframework.web..", "org.springframework.http..")
          .allowEmptyShould(true);

  @ArchTest
  static final ArchRule rest_controller_so_em_pacote_controller =
      classes()
          .that()
          .areAnnotatedWith(org.springframework.web.bind.annotation.RestController.class)
          .should()
          .resideInAPackage("..controller..")
          .andShould()
          .haveSimpleNameEndingWith("Controller")
          .allowEmptyShould(true);

  /** Armadilha do § 16.1: refresh_rotate/login_failed só valem se a transação comitar. */
  @ArchTest
  static final ArchRule sem_transactional_no_auth =
      noClasses()
          .that()
          .resideInAPackage("fr.habitafrance.auth..")
          .should()
          .beAnnotatedWith(org.springframework.transaction.annotation.Transactional.class)
          .orShould()
          .dependOnClassesThat()
          .areAssignableTo(org.springframework.transaction.PlatformTransactionManager.class)
          .allowEmptyShould(true);

  @ArchTest
  static final ArchRule sem_metodo_transactional_no_auth =
      com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noMethods()
          .that()
          .areDeclaredInClassesThat()
          .resideInAPackage("fr.habitafrance.auth..")
          .should()
          .beAnnotatedWith(org.springframework.transaction.annotation.Transactional.class)
          .allowEmptyShould(true);

  @ArchTest
  static final ArchRule sem_system_out =
      GeneralCodingRules.NO_CLASSES_SHOULD_ACCESS_STANDARD_STREAMS;

  @ArchTest
  static final ArchRule sem_java_util_logging =
      GeneralCodingRules.NO_CLASSES_SHOULD_USE_JAVA_UTIL_LOGGING;

  @ArchTest
  static final ArchRule sem_excecoes_genericas =
      GeneralCodingRules.NO_CLASSES_SHOULD_THROW_GENERIC_EXCEPTIONS;

  @ArchTest
  static final ArchRule sem_injecao_por_campo =
      GeneralCodingRules.NO_CLASSES_SHOULD_USE_FIELD_INJECTION;

  /** Garante que a análise NÃO está vazia (senão todas as regras acima passariam no vazio). */
  @ArchTest
  static final ArchRule analise_nao_vazia =
      classes().should().resideInAPackage("fr.habitafrance..").allowEmptyShould(false);
}
