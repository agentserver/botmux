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
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile
COPY . .
ARG BOTMUX_VERSION=3.63.0.1
RUN bun run build \
    && BOTMUX_VERIFY_BAKED_VERSION="${BOTMUX_VERSION}" bun scripts/build-bun-binary.mjs --out /out/botmux \
    && test "$(/out/botmux --version)" = "${BOTMUX_VERSION}" \
    && node scripts/smoke-bun-binary.mjs /out/botmux

# Runtime retains the fork's system tools and Codex installation.
FROM node:24-trixie-slim
# Runtime system dependencies:
# - tmux: default session backend (required)
# - git/curl/ca-certificates: project work and HTTPS
# - canvas libraries/fonts: terminal screenshots
RUN apt-get update && apt-get install -y --no-install-recommends \
    tmux git curl ca-certificates \
    libcairo2 libpango-1.0-0 libpangocairo-1.0-0 \
    libgif7 libjpeg62-turbo librsvg2-2 \
    fonts-noto-cjk fonts-noto-color-emoji \
    && rm -rf /var/lib/apt/lists/*

ARG BOTMUX_VERSION=3.63.0.1
COPY --from=botmux-builder /out/botmux /usr/local/bin/botmux
RUN test "$(botmux --version)" = "${BOTMUX_VERSION}"

ARG CODEX_VERSION=latest
RUN set -eu; \
    CODEX_RELEASE="$CODEX_VERSION" CODEX_INSTALL_DIR=/usr/local/bin CODEX_HOME=/usr/local/share/codex CODEX_NON_INTERACTIVE=1 \
    sh -c 'curl -fsSL https://chatgpt.com/codex/install.sh | sh'; \
    chown -R node:node /usr/local/share/codex; \
    chown -h node:node /usr/local/bin/codex; \
    codex --version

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
RUN command -v botmux && botmux --version && command -v codex && codex --version

# Dashboard & web terminal proxy ports
EXPOSE 7891 8800

# botmux 二进制位于 /usr/local/bin。
CMD ["botmux", "start"]
