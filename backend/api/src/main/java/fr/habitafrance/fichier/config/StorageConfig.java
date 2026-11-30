package fr.habitafrance.fichier.config;

import fr.habitafrance.fichier.repository.FileAccessRepository;
import fr.habitafrance.fichier.repository.FileStore;
import fr.habitafrance.fichier.repository.S3FileStore;
import fr.habitafrance.fichier.service.DefaultDownloadService;
import fr.habitafrance.fichier.service.DefaultRemovalService;
import fr.habitafrance.fichier.service.DefaultUploadService;
import fr.habitafrance.fichier.service.DownloadService;
import fr.habitafrance.fichier.service.FileAuthorizer;
import fr.habitafrance.fichier.service.HmacTicketCodec;
import fr.habitafrance.fichier.service.PolicyFileAuthorizer;
import fr.habitafrance.fichier.service.RemovalService;
import fr.habitafrance.fichier.service.TicketCodec;
import fr.habitafrance.fichier.service.UploadService;
import fr.habitafrance.shared.error.ProblemWriter;
import fr.habitafrance.shared.ratelimit.Throttle;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import org.springframework.boot.web.servlet.FilterRegistrationBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Lazy;
import software.amazon.awssdk.auth.credentials.AwsBasicCredentials;
import software.amazon.awssdk.auth.credentials.StaticCredentialsProvider;
import software.amazon.awssdk.core.checksums.RequestChecksumCalculation;
import software.amazon.awssdk.core.checksums.ResponseChecksumValidation;
import software.amazon.awssdk.http.urlconnection.UrlConnectionHttpClient;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.S3Configuration;
import software.amazon.awssdk.services.s3.presigner.S3Presigner;

/** Beans dos arquivos (E8a). */
@Configuration
public class StorageConfig {

  /** Chave fraca (mas presente) impede a partida; ausente = funcionalidade desligada (503). */
  @Bean
  @Lazy(false)
  TicketCodec ticketCodec(StorageProperties props, Clock clock) {
    byte[] key =
        props.signingKey().isBlank()
            ? new byte
                [StorageProperties
                    .MIN_SIGNING_KEY_BYTES] // inutilizável: o filtro 503 bloqueia tudo
            : props.signingKey().getBytes(StandardCharsets.UTF_8);
    return new HmacTicketCodec(key, clock);
  }

  @Bean
  public S3Client s3Client(StorageProperties props) {
    return S3Client.builder()
        .endpointOverride(URI.create(props.endpoint()))
        .region(Region.of(props.region()))
        .credentialsProvider(credentials(props))
        .forcePathStyle(true)
        .httpClient(UrlConnectionHttpClient.create())
        // checksums opcionais: os padrões recentes do SDK quebram S3 compatíveis
        .requestChecksumCalculation(RequestChecksumCalculation.WHEN_REQUIRED)
        .responseChecksumValidation(ResponseChecksumValidation.WHEN_REQUIRED)
        .build();
  }

  @Bean
  public S3Presigner s3Presigner(StorageProperties props) {
    return S3Presigner.builder()
        .endpointOverride(URI.create(props.publicEndpoint()))
        .region(Region.of(props.region()))
        .credentialsProvider(credentials(props))
        .serviceConfiguration(S3Configuration.builder().pathStyleAccessEnabled(true).build())
        .build();
  }

  private static StaticCredentialsProvider credentials(StorageProperties props) {
    return StaticCredentialsProvider.create(
        AwsBasicCredentials.create(
            props.accessKey().isBlank() ? "unset" : props.accessKey(),
            props.secretKey().isBlank() ? "unset" : props.secretKey()));
  }

  @Bean
  FileStore fileStore(S3Client s3, S3Presigner presigner, StorageProperties props) {
    return new S3FileStore(s3, presigner, props);
  }

  @Bean
  FileAuthorizer fileAuthorizer(FileAccessRepository access) {
    return PolicyFileAuthorizer.standard(access);
  }

  @Bean
  UploadService uploadService(
      FileAuthorizer authorizer,
      FileStore store,
      TicketCodec codec,
      Throttle throttle,
      Clock clock,
      StorageProperties props) {
    return new DefaultUploadService(authorizer, store, codec, throttle, clock, props);
  }

  @Bean
  DownloadService downloadService(
      FileAuthorizer authorizer, FileStore store, Throttle throttle, StorageProperties props) {
    return new DefaultDownloadService(authorizer, store, throttle, props);
  }

  @Bean
  RemovalService removalService(
      FileAuthorizer authorizer, FileStore store, Throttle throttle, StorageProperties props) {
    return new DefaultRemovalService(authorizer, store, throttle, props);
  }

  /** Sem chave/credenciais as rotas /storage/v1 respondem 503 (o resto da API segue de pé). */
  @Bean
  FilterRegistrationBean<StorageAvailabilityFilter> storageAvailabilityFilter(
      StorageProperties props, ProblemWriter writer) {
    FilterRegistrationBean<StorageAvailabilityFilter> bean =
        new FilterRegistrationBean<>(new StorageAvailabilityFilter(props, writer));
    bean.addUrlPatterns("/storage/v1/*");
    return bean;
  }
}
