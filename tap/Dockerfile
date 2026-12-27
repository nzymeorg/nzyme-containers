# syntax=docker/dockerfile:1
#
# The build context is the repository: docker build --file tap/Dockerfile .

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

# Same Debian release as the final stage: the binary links against its libraries.
FROM docker.io/library/rust:1-trixie AS from-source
RUN apt-get update \
    && apt-get install -y --no-install-recommends pkg-config libpcap-dev libdbus-1-dev libudev-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /build
COPY --from=source /tap /build
RUN --mount=type=cache,target=/usr/local/cargo/registry,sharing=locked \
    --mount=type=cache,target=/build/target,sharing=locked \
    cargo build --release --locked \
    && mkdir /out \
    && cp target/release/nzyme-tap nzyme-tap.conf.example packaging/debian/udev/60-nzyme-tap.rules /out/

# Nothing of the package runs here, so this stage always runs natively.
FROM --platform=$BUILDPLATFORM docker.io/library/debian:trixie-slim AS from-release
ARG TARGETARCH
ARG NZYME_REF
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl openssl \
    && rm -rf /var/lib/apt/lists/*
RUN --mount=type=bind,source=fetch-release-package.sh,target=/fetch-release-package.sh \
    sh /fetch-release-package.sh tap "$NZYME_REF" "$TARGETARCH" /package \
    && mkdir /out \
    && mv /package/usr/bin/nzyme-tap /package/etc/nzyme/nzyme-tap.conf.example \
        /package/usr/lib/udev/rules.d/60-nzyme-tap.rules /out/

FROM from-$NZYME_ORIGIN AS nzyme

FROM docker.io/library/debian:trixie-slim

ARG NZYME_REF
LABEL org.opencontainers.image.title="nzyme-tap" \
      org.opencontainers.image.description="Nzyme tap" \
      org.opencontainers.image.url="https://www.nzyme.org/" \
      org.opencontainers.image.source="https://github.com/nzymeorg/nzyme" \
      org.opencontainers.image.version="$NZYME_REF" \
      org.opencontainers.image.licenses="SSPL-1.0"

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libcap2-bin libpcap0.8t64 libdbus-1-3 libudev1 \
    && rm -rf /var/lib/apt/lists/*

# A fixed numeric ID, so that the configuration file, the volume and USB devices can be given to it from the outside.
RUN groupadd --system --gid 10002 nzyme-tap \
    && useradd --system --uid 10002 --gid nzyme-tap --home-dir /var/lib/nzyme-tap --no-create-home \
        --shell /usr/sbin/nologin nzyme-tap \
    && install -d -o nzyme-tap -g nzyme-tap -m 750 /var/lib/nzyme-tap \
    && install -d -m 755 /etc/nzyme /usr/share/nzyme-tap

# The tap does not run as root. The two capabilities it needs are on the binary, like a setuid bit that only grants
# these two, and only if the container was started with them. Copied and marked in one step: marking a file of an
# earlier layer would store the binary twice.
RUN --mount=type=bind,from=nzyme,source=/out,target=/out \
    --mount=type=bind,source=tap/default-config.sh,target=/default-config.sh \
    install -m 755 /out/nzyme-tap /usr/bin/nzyme-tap \
    && setcap cap_net_raw,cap_net_admin+ep /usr/bin/nzyme-tap \
    # The image has no /var/log/nzyme-tap. The panic log goes next to the journal, on the volume.
    && sed 's#/var/log/nzyme-tap/panic.log#/var/lib/nzyme-tap/panic.log#' /out/nzyme-tap.conf.example \
        > /etc/nzyme/nzyme-tap.conf.example \
    && grep -q /var/lib/nzyme-tap/panic.log /etc/nzyme/nzyme-tap.conf.example \
    # The configuration the tap starts with when none is mounted. Not writable for the tap, not readable for others.
    && sh /default-config.sh /etc/nzyme/nzyme-tap.conf.example /etc/nzyme/nzyme-tap.conf \
    && chown root:nzyme-tap /etc/nzyme/nzyme-tap.conf \
    && chmod 640 /etc/nzyme/nzyme-tap.conf \
    # The udev rules of the package, for the group of the container user instead of the group of the package.
    && sed 's#GROUP="nzyme-tap"#GROUP="10002"#' /out/60-nzyme-tap.rules \
        > /usr/share/nzyme-tap/60-nzyme-tap-container.rules \
    && grep -q 'GROUP="10002"' /usr/share/nzyme-tap/60-nzyme-tap-container.rules

# For hosts with AppArmor, when the tap reads Bluetooth. See the README.
COPY --chmod=644 tap/host/nzyme-tap-container.apparmor /usr/share/nzyme-tap/nzyme-tap-container.apparmor

# Nothing else in the image hands out privileges: no program keeps a setuid or setgid bit. The examples also set
# no-new-privileges, which the capabilities of the tap binary get through because the container starts with them.
RUN find / -xdev -type f -perm /6000 -exec chmod a-s {} +

# The default configuration reads this one and NZYME_TAP_LEADER_URI and NZYME_TAP_LEADER_SECRET, which have no
# default, from the environment.
ENV NZYME_TAP_ACCEPT_INSECURE_CERTS=false

USER 10002:10002
VOLUME /var/lib/nzyme-tap

ENTRYPOINT ["/usr/bin/nzyme-tap"]
CMD ["--configuration-file", "/etc/nzyme/nzyme-tap.conf", "--log-level", "info"]
