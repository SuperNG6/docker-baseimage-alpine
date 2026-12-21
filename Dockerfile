ARG VERSION=3.25.1
ARG S6_VERSION=s6v2

FROM alpine:${VERSION} AS alpine-base
FROM alpine-base AS rootfs-stage
WORKDIR /downloads
RUN apk add --no-cache bash wget ca-certificates tar xz
COPY install.sh s6-v2.sha256 ./
ARG TARGETARCH
ARG TARGETVARIANT
ARG S6_VERSION
ARG S6_OVERLAY_VERSION=3.2.3.2
RUN bash install.sh

FROM alpine-base AS runtime
LABEL maintainer="NG6"
ENV PS1="$(whoami)@$(hostname):$(pwd)\\$ " HOME="/root" TERM="xterm"
RUN apk add --no-cache bash curl wget ca-certificates coreutils procps shadow tzdata && \
    groupmod -g 1000 users && \
    useradd -u 911 -U -d /config -s /bin/false abc && \
    usermod -G users abc && \
    mkdir -p /app /config /defaults
COPY --from=rootfs-stage /downloads/s6-overlay/ /
COPY root/common/ /

# v2 保留 Docker Mods 和旧版 with-contenv。
FROM runtime AS runtime-s6v2
COPY patch/ /tmp/patch/
RUN apk add --no-cache --virtual build-dependencies patch tar && \
    mv /usr/bin/with-contenv /usr/bin/with-contenvb && \
    patch -u /etc/s6/init/init-stage2 -i /tmp/patch/etc/s6/init/init-stage2.patch && \
    apk del --purge build-dependencies && rm -rf /tmp/patch
COPY root/s6v2/ /

FROM runtime AS runtime-s6v3
ENV S6_CMD_WAIT_FOR_SERVICES_MAXTIME="0" \
    S6_CMD_ARG0="/command/with-contenv" \
    S6_VERBOSITY=1
RUN for tool in /command/*; do \
        [ -e "/bin/${tool##*/}" ] || [ -L "/bin/${tool##*/}" ] || ln -s "$tool" "/bin/${tool##*/}"; \
    done

# Register the compatibility oneshot before overlay processes legacy scripts.
# Leave the upstream stage-2 hook available to downstream images.
RUN set -eu; \
    sources=/package/admin/s6-overlay/etc/s6-rc/sources; \
    test -f "$sources/fix-attrs/type"; \
    mkdir -p "$sources/fix-attrs/dependencies.d" "$sources/base-legacy-compat"; \
    touch "$sources/fix-attrs/dependencies.d/base-legacy-compat"; \
    echo oneshot > "$sources/base-legacy-compat/type"; \
    echo /usr/libexec/superng6/legacy-compat > "$sources/base-legacy-compat/up"; \
    mkdir -p /usr/libexec/superng6/compat-bin /etc/s6-overlay/scripts; \
    ln -s /usr/libexec/superng6/legacy-compat /etc/s6-overlay/scripts/legacy-compat; \
    ln -s /usr/bin/with-contenv /usr/libexec/superng6/compat-bin/with-contenv; \
    mv /init /usr/libexec/superng6/overlay-init

COPY root/s6v3/ /

FROM runtime-${S6_VERSION}
ENTRYPOINT ["/init"]
