# Ork (https://github.com/orkbox/ork) as a container image: upstream code, unchanged.
#
#   Ork runs in its single-user mode (no ORK_RUN_MODE), as uid/gid 568 (TrueNAS "apps").
#   No systemd: Ork already falls back to starting its tmux server directly, and skips the
#   knowledgebase unit; the entrypoint runs kb.py itself. nginx in front sets the proxy
#   headers Ork expects (it binds to 127.0.0.1 and trusts loopback only without them).
FROM debian:bookworm-slim

ARG ORK_REPO=https://github.com/orkbox/ork.git
ARG ORK_REF=v0.1.0

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      python3 python3-cryptography git tmux ttyd rsync curl ca-certificates \
      nginx-light openssl tini openssh-client xz-utils procps iproute2 less \
 && rm -rf /var/lib/apt/lists/*

RUN groupadd -g 568 ork && useradd -u 568 -g 568 -d /data/home -M -s /bin/bash ork

# Code: read-only, not a git clone (Ork then refuses self-updates: the image is updated instead).
RUN git clone --depth 1 --branch "$ORK_REF" "$ORK_REPO" /opt/ork \
 && rm -rf /opt/ork/.git /opt/ork/logs \
 && ln -s /data/logs /opt/ork/logs \
 && python3 -m compileall -q /opt/ork

COPY rootfs/ /

ENV ORK_HOME=/data \
    ORK_VAULT_KEY=/data/secrets/vault.key \
    HOME=/data/home \
    USER=ork \
    LOGNAME=ork \
    ORK_PORT=8888 \
    ORK_KB_PORT=19700 \
    ORK_HTTP_PORT=8080 \
    ORK_TLS=off \
    PYTHONDONTWRITEBYTECODE=1 \
    LANG=C.UTF-8 \
    TZ=Etc/UTC

USER 568:568
WORKDIR /data
VOLUME /data
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl -fsS -o /dev/null "http://127.0.0.1:${ORK_PORT}/api/info" || exit 1

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/ork-entrypoint"]
