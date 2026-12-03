# syntax=docker/dockerfile:1

# botmux 基础镜像：安装 GitHub Release 的自包含二进制。
FROM node:trixie-slim

# Runtime system dependencies:
# - tmux: default session backend (required)
# - git/curl/ca-certificates: project work and HTTPS
# - canvas libraries/fonts: terminal screenshots
RUN apt-get update && apt-get install -y --no-install-recommends \
    tmux git curl ca-certificates zsh \
    libcairo2 libpango-1.0-0 libpangocairo-1.0-0 \
    libgif7 libjpeg62-turbo librsvg2-2 \
    fonts-noto-cjk fonts-noto-color-emoji \
    && rm -rf /var/lib/apt/lists/*

ARG TARGETARCH
ARG BOTMUX_VERSION=3.60.0
ARG BOTMUX_VERSION_OVERRIDE
RUN set -eu; \
    version="${BOTMUX_VERSION_OVERRIDE:-$BOTMUX_VERSION}"; \
    case "$TARGETARCH" in amd64) arch=x64 ;; arm64) arch=arm64 ;; *) exit 1 ;; esac; \
    case "$version" in \
      latest) release=https://github.com/deepcoldy/botmux/releases/latest/download ;; \
      *) release="https://github.com/deepcoldy/botmux/releases/download/v${version#v}" ;; \
    esac; \
    asset="botmux-linux-$arch"; \
    work="$(mktemp -d)"; \
    cd "$work"; \
    curl -fsSL --retry 3 "$release/$asset" -o "$asset"; \
    curl -fsSL --retry 3 "$release/$asset.sha256" -o "$asset.sha256"; \
    sha256sum -c "$asset.sha256"; \
    install -m 0755 "$asset" /usr/local/bin/botmux; \
    cd /; \
    rm -r "$work"

ARG CODEX_VERSION=0.173.0
ARG CODEX_SHA256_AMD64=9ea3669c8878de6578d8ad86653362d9f06b2bc285247a15857a7f845ce13dec
ARG CODEX_SHA256_ARM64=607daed39194a57a0ce487e8dd201004c7648e2a07e7bda7d03a275f03e1a24c
RUN set -eu; \
    case "$TARGETARCH" in \
      amd64) arch=x86_64; sha="$CODEX_SHA256_AMD64" ;; \
      arm64) arch=aarch64; sha="$CODEX_SHA256_ARM64" ;; \
      *) exit 1 ;; \
    esac; \
    archive="$(mktemp)"; \
    release="https://github.com/openai/codex/releases/download/rust-v$CODEX_VERSION"; \
    curl -fsSL --retry 3 "$release/codex-package-$arch-unknown-linux-musl.tar.gz" -o "$archive"; \
    printf '%s  %s\n' "$sha" "$archive" | sha256sum -c -; \
    mkdir -p /opt/codex; \
    tar -xzf "$archive" --no-same-owner --no-same-permissions -C /opt/codex; \
    for executable in codex codex-code-mode-host codex-exec-server; do \
      test -x "/opt/codex/bin/$executable"; \
      ln -s "/opt/codex/bin/$executable" "/usr/local/bin/$executable"; \
    done; \
    rm "$archive"

WORKDIR /home/node

# App home and default CLI working directory.
RUN mkdir -p /home/node/.botmux \
    && chown -R node:node /home/node

USER node

ENV NODE_ENV=production
ENV SESSION_DATA_DIR=/home/node/.botmux/data
ENV HOME=/home/node
ENV WORKING_DIR=/home/node

# 用最终的非 root 身份校验二进制。
RUN set -eu; \
    version="${BOTMUX_VERSION_OVERRIDE:-$BOTMUX_VERSION}"; \
    installed="$(botmux --version)"; \
    printf 'botmux %s\n' "$installed"; \
    if [ "$version" != latest ]; then test "$installed" = "${version#v}"; fi; \
    test "$(codex --version)" = "codex-cli $CODEX_VERSION"; \
    codex --version

# Dashboard & web terminal proxy ports
EXPOSE 7891 8800

# botmux 二进制位于 /usr/local/bin。
CMD ["botmux", "start"]
