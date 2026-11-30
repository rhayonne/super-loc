# syntax=docker/dockerfile:1.7
# Imagem do backend HabitaFrance (Java 25 / Spring Boot 4.2.0). Multi-stage; versões FIXADAS por tag+digest.
# Build:  sg docker -c "docker compose --env-file .env -f infra/docker-compose.pg.yml build api"

# ---------- 1) build (Maven + JDK 25) ----------
FROM maven:3.9.11-eclipse-temurin-25@sha256:407c4423cec0cf2981055bc2c6c0dc211d9605b6669279b95997f2d1c7e91e2c AS build
WORKDIR /src
COPY pom.xml .
# dependências em camada própria (só rebaixa se o pom mudar)
RUN --mount=type=cache,target=/root/.m2 mvn -B -q dependency:go-offline
COPY src ./src
# Os testes rodam em scripts/api/verify.sh (precisam do sandbox Postgres): aqui só empacota.
RUN --mount=type=cache,target=/root/.m2 mvn -B -q -DskipTests -Djacoco.skip=true -Dspotless.check.skip=true package \
 && java -Djarmode=tools -jar target/api.jar extract --destination /extracted

# ---------- 2) cache AOT/CDS (JDK 25: classes carregadas e linkadas, partida mais rápida e menos RAM) ----------
FROM eclipse-temurin:25.0.1_8-jre AS aot
# mesmas flags de JVM do runtime (GC, heap, JIT) para o cache combinar; a lazy-initialization é só do runtime
ARG JVM_FLAGS="-XX:+UseSerialGC -Xmx160m -Xss512k -XX:MaxMetaspaceSize=96m -XX:ReservedCodeCacheSize=32m -XX:-UsePerfData -XX:TieredStopAtLevel=1"
WORKDIR /app
COPY --from=build /extracted/ ./
# execução de "treino": sobe o contexto Spring e sai (sem banco: o pool é preguiçoso); segredo FALSO só para este passo
RUN AUTH_JWT_SECRET="treino-aot-$(head -c 48 /dev/zero | tr '\0' 'x')" \
    java $JVM_FLAGS -XX:AOTCacheOutput=/app/api.aot -Dspring.context.exit=onRefresh -jar api.jar >/dev/null 2>&1 || true

# ---------- 3) runtime ----------
FROM eclipse-temurin:25.0.1_8-jre
ARG JVM_FLAGS="-XX:+UseSerialGC -Xmx160m -Xss512k -XX:MaxMetaspaceSize=96m -XX:ReservedCodeCacheSize=32m -XX:-UsePerfData -XX:TieredStopAtLevel=1"
RUN useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin api
WORKDIR /app
COPY --from=aot /app/ ./
USER 10001:10001
EXPOSE 8080
# Ajustes de memória MEDIDOS (docs/infra/BACKEND_SPRING.md § E3, variante 8; heap 96 -> 160 MiB na E9a, § 13.5: 500 streams SSE custam ~100 KiB de heap cada): GC série, só C1, sem perfdata,
# inicialização preguiçosa (as beans de segurança são @Lazy(false): segredo fraco ainda impede a partida) e cache AOT.
ENV JAVA_OPTS="$JVM_FLAGS -Dspring.main.lazy-initialization=true -XX:AOTCache=/app/api.aot"
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/api.jar"]
