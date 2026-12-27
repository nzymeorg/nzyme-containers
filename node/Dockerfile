# syntax=docker/dockerfile:1
#
# The build context is the repository: docker build --file node/Dockerfile .

# source: compiles the branch or tag NZYME_REF of Nzyme.
# release: takes the signed package of the release NZYME_REF from releases.nzyme.org.
ARG NZYME_ORIGIN=source
ARG NZYME_REPOSITORY=https://github.com/nzymeorg/nzyme.git
ARG NZYME_REF=master

FROM --platform=$BUILDPLATFORM docker.io/library/debian:trixie-slim AS clone
ARG NZYME_REPOSITORY
ARG NZYME_REF
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates git \
    && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch "$NZYME_REF" "$NZYME_REPOSITORY" /nzyme

# A build context named "source" replaces this stage. That is how build.sh builds from a local checkout.
FROM scratch AS source
COPY --from=clone /nzyme /

# Java and the web interface build are the same on every architecture, so this stage always runs natively. Only the
# bundled JRE differs: the same release the .deb package ships, pinned in the pom.xml of Nzyme.
FROM --platform=$BUILDPLATFORM docker.io/library/maven:3.9-eclipse-temurin-25 AS from-source
ARG TARGETARCH
# The Node.js release that the Nzyme build downloads for the web interface links against libatomic.
RUN apt-get update \
    && apt-get install -y --no-install-recommends libatomic1 \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /build
COPY --from=source / /build
RUN --mount=type=cache,target=/root/.m2 \
    if [ "$TARGETARCH" = "arm64" ]; then PROFILES="-Paarch64"; fi \
    && mvn --batch-mode --no-transfer-progress package -DskipTests -Djdeb.skip=true $PROFILES \
    && mkdir /out \
    && cp "$(find target -maxdepth 1 -name 'nzyme-*.jar' ! -name 'original-*')" /out/nzyme.jar \
    && cp -a target/jvm/runtime /out/jvm

# Nothing of the package runs here, so this stage runs natively as well.
FROM --platform=$BUILDPLATFORM docker.io/library/debian:trixie-slim AS from-release
ARG TARGETARCH
ARG NZYME_REF
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl openssl \
    && rm -rf /var/lib/apt/lists/*
RUN --mount=type=bind,source=fetch-release-package.sh,target=/fetch-release-package.sh \
    sh /fetch-release-package.sh node "$NZYME_REF" "$TARGETARCH" /package \
    && mkdir /out \
    && mv "/package/usr/share/nzyme/lib/nzyme-$NZYME_REF.jar" /out/nzyme.jar \
    && mv /package/usr/share/nzyme/jvm /out/jvm

FROM from-$NZYME_ORIGIN AS nzyme

FROM docker.io/library/debian:trixie-slim

ARG NZYME_REF
LABEL org.opencontainers.image.title="nzyme-node" \
      org.opencontainers.image.description="Nzyme node" \
      org.opencontainers.image.url="https://www.nzyme.org/" \
      org.opencontainers.image.source="https://github.com/nzymeorg/nzyme" \
      org.opencontainers.image.version="$NZYME_REF" \
      org.opencontainers.image.licenses="SSPL-1.0"

# curl is only here for nzyme-healthcheck.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

# A fixed numeric ID, so that volumes and mounted files can be given to it from the outside.
RUN groupadd --system --gid 10001 nzyme \
    && useradd --system --uid 10001 --gid nzyme --home-dir /var/lib/nzyme --no-create-home \
        --shell /usr/sbin/nologin nzyme \
    && install -d -o nzyme -g nzyme -m 750 /var/lib/nzyme \
    && install -d -o root -g nzyme -m 750 /etc/nzyme

COPY --from=nzyme /out/jvm /usr/share/nzyme/jvm
COPY --from=nzyme /out/nzyme.jar /usr/share/nzyme/nzyme.jar
COPY --chown=root:nzyme --chmod=640 node/nzyme.conf node/log4j2-container.xml /etc/nzyme/
COPY --chmod=755 node/entrypoint.sh /usr/local/bin/nzyme
COPY --chmod=755 node/healthcheck.sh /usr/local/bin/nzyme-healthcheck

USER 10001:10001
WORKDIR /var/lib/nzyme
VOLUME /var/lib/nzyme
EXPOSE 22900

ENTRYPOINT ["/usr/local/bin/nzyme"]
