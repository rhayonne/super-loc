package fr.habitafrance;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.Arrays;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/** O contexto não pode trazer o "usuário padrão com senha gerada no log" do Spring Security. */
@SpringBootTest
@ActiveProfiles("test")
class ContextHardeningIT {
  @MockitoBean(name = "backgroundMailSender")
  fr.habitafrance.shared.mail.MailSender mail;

  @Autowired ApplicationContext ctx;

  @Test
  void nao_existe_user_details_service_padrao() {
    assertThat(ctx.getBeansOfType(UserDetailsService.class)).isEmpty();
  }

  @Test
  void nenhum_bean_de_actuator_nem_endpoint_extra_exposto() {
    assertThat(
            Arrays.stream(ctx.getBeanDefinitionNames())
                .filter(n -> n.toLowerCase().contains("actuator")))
        .isEmpty();
  }
}
