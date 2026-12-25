FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /src
COPY pom.xml .
RUN mvn -q dependency:go-offline
COPY src ./src
RUN mvn -q package -DskipTests

FROM eclipse-temurin:21-jre
RUN apt-get update \
 && apt-get install -y --no-install-recommends tesseract-ocr tesseract-ocr-eng \
 && rm -rf /var/lib/apt/lists/*
COPY --from=build /src/target/receipts-1.0.0.jar /app.jar
# Small free tiers (Render: 512 MB) also run Tesseract, so keep the JVM heap well under the limit.
# One Tesseract thread keeps its memory low too.
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=50 -XX:+UseSerialGC -XX:TieredStopAtLevel=1 -Xss512k" \
    OMP_THREAD_LIMIT=1
EXPOSE 8080
# Hosts like Render set PORT; application.properties reads it (default 8080).
ENTRYPOINT ["java", "-jar", "/app.jar"]
