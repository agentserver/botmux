# syntax=docker/dockerfile:1

# Runtime contains the official standalone BotMux binary, Codex CLI and DSH.
FROM node:trixie-slim
# Runtime system dependencies:
# - tmux: default session backend (required)
# - git/curl/ca-certificates: project work and HTTPS
# - canvas libraries/fonts: terminal screenshots
# - Python and shell tools: incident diagnostics
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    tmux git curl ca-certificates tzdata libstdc++6 libatomic1 \
    python3 python-is-python3 python3-pip python3-venv \
    jq ripgrep procps file \
    libcairo2 libpango-1.0-0 libpangocairo-1.0-0 \
    libgif7 libjpeg62-turbo librsvg2-2 \
    fonts-noto-cjk fonts-noto-color-emoji \
    && rm -rf /var/lib/apt/lists/*

# Keep diagnostic libraries available to the system Python interpreter.
RUN python3 -m pip install --no-cache-dir --only-binary=:all: \
      --target "$(python3 -c 'import sysconfig; print(sysconfig.get_path("purelib"))')" \
      'PyYAML==6.0.4' 'cel-python==0.5.0'

ARG BOTMUX_VERSION=3.97.0
ARG TARGETARCH
# SHA-512 integrity of the standalone platform packages on the npm registry.
ARG BOTMUX_SHA512_AMD64=92e3c739d2c1a67e4a1b307b4e96e557bf79b5de6759582c04383f1f5a31256480885410d59f733d98014d89d4366ce3f40b52492f6d519487d7146f559b6c39
ARG BOTMUX_SHA512_ARM64=7c1b95f45be9355c8181922651ebddc615ae1b327168f51839b99d73905edf1809af1d5bcf6197f4c517aaeffb6f02a38a6d2fb30421f21b77bd9f9fd4ecd3ee
RUN set -eu; \
    case "$TARGETARCH" in \
      amd64) pkg=botmux-linux-x64; digest="$BOTMUX_SHA512_AMD64" ;; \
      arm64) pkg=botmux-linux-arm64; digest="$BOTMUX_SHA512_ARM64" ;; \
      *) printf 'Unsupported BotMux architecture: %s\n' "$TARGETARCH" >&2; exit 1 ;; \
    esac; \
    archive="$(mktemp)"; \
    curl -fsSL --retry 3 --connect-timeout 15 --max-time 180 \
      "https://registry.npmjs.org/$pkg/-/$pkg-$BOTMUX_VERSION.tgz" -o "$archive"; \
    printf '%s  %s\n' "$digest" "$archive" | sha512sum -c -; \
    tar -xOzf "$archive" package/botmux > /usr/local/bin/botmux; \
    chmod 0755 /usr/local/bin/botmux; \
    rm "$archive"; \
    test "$(botmux --version)" = "$BOTMUX_VERSION"

ARG CODEX_VERSION=0.180.0
RUN set -eu; \
    curl -fsSL https://chatgpt.com/codex/install.sh -o /tmp/codex-install.sh; \
    CODEX_RELEASE="$CODEX_VERSION" CODEX_INSTALL_DIR=/usr/local/bin CODEX_HOME=/usr/local/share/codex CODEX_NON_INTERACTIVE=1 \
      sh /tmp/codex-install.sh; \
    rm /tmp/codex-install.sh; \
    chown -R node:node /usr/local/share/codex; \
    chown -h node:node /usr/local/bin/codex; \
    test "$(codex --version)" = "codex-cli $CODEX_VERSION"

ARG DSH_VERSION=0.3.0-rc.4
RUN --mount=type=cache,target=/root/.npm \
    npm install --global --omit=dev --engine-strict --no-audit --no-fund \
      "@deepseek-ai/dsh@$DSH_VERSION" pnpm@10.34.10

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
    && node --version \
    && test "$(dsh --version)" = "$DSH_VERSION" \
    && dsh --profile botmux --from-default-profile sdk --dump-config >/dev/null \
    && python3 -I -c 'import celpy, yaml' \
    && jq --version && rg --version && /bin/ps --version && file --version

# Dashboard & web terminal proxy ports
EXPOSE 7891 8800

# botmux 二进制位于 /usr/local/bin。
ENTRYPOINT []
CMD ["botmux", "start"]
