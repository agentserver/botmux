# syntax=docker/dockerfile:1

# Compile this checkout so the image includes the fork patches.
FROM oven/bun:1.4.4 AS bun-runtime
FROM node:24-trixie-slim AS botmux-builder
COPY --from=bun-runtime /usr/local/bin/bun /usr/local/bin/bun
RUN apt-get update && apt-get install -y --no-install-recommends \
    git ca-certificates python3 make g++ tmux \
    libcairo2 libpango-1.0-0 libpangocairo-1.0-0 \
    libgif7 libjpeg62-turbo librsvg2-2 fonts-noto-cjk fonts-noto-color-emoji \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src/botmux
COPY . .
RUN bun install --frozen-lockfile
ARG BOTMUX_VERSION=3.65.0
RUN bun run test test/trigger-env.test.ts test/trigger-env-capacity.test.ts \
      test/trigger-session-turn-idempotency.test.ts test/worker-trigger-env.integration.test.ts \
    && bun run build \
    && BOTMUX_VERIFY_BAKED_VERSION="${BOTMUX_VERSION}" bun scripts/build-bun-binary.mjs --out /out/botmux \
    && test "$(/out/botmux --version)" = "${BOTMUX_VERSION}" \
    && node scripts/smoke-bun-binary.mjs /out/botmux

# Runtime contains the standalone BotMux binary and Codex CLI.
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

ARG BOTMUX_VERSION=3.65.0
COPY --from=botmux-builder /out/botmux /usr/local/bin/botmux
RUN test "$(botmux --version)" = "${BOTMUX_VERSION}"

ARG CODEX_VERSION=0.175.0
RUN set -eu; \
    curl -fsSL https://chatgpt.com/codex/install.sh -o /tmp/codex-install.sh; \
    CODEX_RELEASE="$CODEX_VERSION" CODEX_INSTALL_DIR=/usr/local/bin CODEX_HOME=/usr/local/share/codex CODEX_NON_INTERACTIVE=1 \
      sh /tmp/codex-install.sh; \
    rm /tmp/codex-install.sh; \
    chown -R node:node /usr/local/share/codex; \
    chown -h node:node /usr/local/bin/codex; \
    test "$(codex --version)" = "codex-cli $CODEX_VERSION"

WORKDIR /home/node

# Codex obtains the timezone name from the OS localtime link on Linux.
ARG RUNTIME_TIMEZONE=Etc/UTC
RUN test -f "/usr/share/zoneinfo/$RUNTIME_TIMEZONE" \
    && ln -snf "/usr/share/zoneinfo/$RUNTIME_TIMEZONE" /etc/localtime \
    && printf '%s\n' "$RUNTIME_TIMEZONE" > /etc/timezone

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
