# syntax=docker/dockerfile:1

# Runtime contains the official standalone BotMux binary and Codex CLI.
FROM debian:trixie-slim
# Runtime system dependencies:
# - tmux: default session backend (required)
# - git/curl/ca-certificates: project work and HTTPS
# - canvas libraries/fonts: terminal screenshots
# - Python and shell tools: incident diagnostics
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    tmux git curl ca-certificates tzdata libstdc++6 \
    python3 python-is-python3 python3-pip python3-venv \
    jq ripgrep procps file \
    libcairo2 libpango-1.0-0 libpangocairo-1.0-0 \
    libgif7 libjpeg62-turbo librsvg2-2 \
    fonts-noto-cjk fonts-noto-color-emoji \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 1000 node \
    && useradd --uid 1000 --gid 1000 --create-home --shell /bin/bash node

# Keep diagnostic libraries available to the system Python interpreter.
RUN python3 -m pip install --no-cache-dir --only-binary=:all: \
      --target "$(python3 -c 'import sysconfig; print(sysconfig.get_path("purelib"))')" \
      'PyYAML==6.0.4' 'cel-python==0.5.0'

ARG BOTMUX_VERSION=3.68.0
ARG TARGETARCH
ARG BOTMUX_SHA256_AMD64=d0d9cafd988b65f5a5e5d79e491916dcbbad67d88f7d1d7de9d542be7aa8d317
ARG BOTMUX_SHA256_ARM64=edf58f2065a0253c4032f41d01aeb64d7eaa6e775db3935e30c1dda6c31d8b91
RUN set -eu; \
    case "$TARGETARCH" in \
      amd64) asset=botmux-linux-x64; digest="$BOTMUX_SHA256_AMD64" ;; \
      arm64) asset=botmux-linux-arm64; digest="$BOTMUX_SHA256_ARM64" ;; \
      *) printf 'Unsupported BotMux architecture: %s\n' "$TARGETARCH" >&2; exit 1 ;; \
    esac; \
    binary="$(mktemp)"; \
    curl -fsSL --retry 3 --connect-timeout 15 --max-time 180 \
      "https://github.com/deepcoldy/botmux/releases/download/v${BOTMUX_VERSION}/$asset" -o "$binary"; \
    printf '%s  %s\n' "$digest" "$binary" | sha256sum -c -; \
    install -m 0755 "$binary" /usr/local/bin/botmux; \
    rm "$binary"; \
    test "$(botmux --version)" = "$BOTMUX_VERSION"

ARG CODEX_VERSION=0.177.1
RUN set -eu; \
    curl -fsSL https://chatgpt.com/codex/install.sh -o /tmp/codex-install.sh; \
    CODEX_RELEASE="$CODEX_VERSION" CODEX_INSTALL_DIR=/usr/local/bin CODEX_HOME=/usr/local/share/codex CODEX_NON_INTERACTIVE=1 \
      sh /tmp/codex-install.sh; \
    rm /tmp/codex-install.sh; \
    chown -R node:node /usr/local/share/codex; \
    chown -h node:node /usr/local/bin/codex; \
    test "$(codex --version)" = "codex-cli $CODEX_VERSION"

WORKDIR /home/node

# App home and default CLI working directory.
RUN install -d -o node -g node /home/node/.botmux

USER node

ENV NODE_ENV=production
ENV SESSION_DATA_DIR=/home/node/.botmux/data
ENV HOME=/home/node
ENV WORKING_DIR=/home/node

# 用最终的非 root 身份校验二进制。
RUN --network=none botmux --version \
    && botmux capabilities --json >/dev/null \
    && codex --version \
    && python3 -I -c 'import celpy, yaml' \
    && jq --version && rg --version && /bin/ps --version && file --version

# Dashboard & web terminal proxy ports
EXPOSE 7891 8800

# botmux 二进制位于 /usr/local/bin。
CMD ["botmux", "start"]
