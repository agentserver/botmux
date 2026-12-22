# syntax=docker/dockerfile:1

FROM node:24.24.0-trixie-slim@sha256:fc3d17e5f2086c620cceb5410af6a7b1e44e6e3079865fbd991101784c896fe6 AS dsh-install
ARG DSH_VERSION=0.3.0-rc.4
RUN npm install --prefix /opt/dsh --omit=dev --engine-strict --no-audit --no-fund \
    "@deepseek-ai/dsh@$DSH_VERSION" pnpm@10.34.10

# Runtime contains the official standalone BotMux binary, Codex CLI and DSH.
FROM debian:trixie-slim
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
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 1000 node \
    && useradd --uid 1000 --gid 1000 --create-home --shell /bin/bash node

# Keep diagnostic libraries available to the system Python interpreter.
RUN python3 -m pip install --no-cache-dir --only-binary=:all: \
      --target "$(python3 -c 'import sysconfig; print(sysconfig.get_path("purelib"))')" \
      'PyYAML==6.0.4' 'cel-python==0.5.0'

ARG BOTMUX_VERSION=3.85.0
ARG TARGETARCH
# SHA-512 integrity of the standalone platform packages on the npm registry.
ARG BOTMUX_SHA512_AMD64=9036a9a584f9cc859225f56225e4dd0d1957d410dff395ffdf86763da18b72ae948202a7208b697169273bb415f478cf8c7b7afb2801e3bb1eca344ef3a8f9bb
ARG BOTMUX_SHA512_ARM64=eb0631c9458a05b4fd22612b6938d38b5cf10ca0f86ee2a9123541ec1845ac2942226a79b46664a2330455ab80385445a153d7efe07c1d184b3c87646639b9ed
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

ARG CODEX_VERSION=0.179.0
RUN set -eu; \
    curl -fsSL https://chatgpt.com/codex/install.sh -o /tmp/codex-install.sh; \
    CODEX_RELEASE="$CODEX_VERSION" CODEX_INSTALL_DIR=/usr/local/bin CODEX_HOME=/usr/local/share/codex CODEX_NON_INTERACTIVE=1 \
      sh /tmp/codex-install.sh; \
    rm /tmp/codex-install.sh; \
    chown -R node:node /usr/local/share/codex; \
    chown -h node:node /usr/local/bin/codex; \
    test "$(codex --version)" = "codex-cli $CODEX_VERSION"

COPY --from=dsh-install /usr/local/bin/node /opt/dsh/bin/node
COPY --from=dsh-install /opt/dsh/node_modules /opt/dsh/node_modules
COPY --chmod=0755 <<'EOF' /usr/local/bin/dsh
#!/bin/sh
export PATH="/opt/dsh/bin:/opt/dsh/node_modules/.bin:$PATH"
exec /opt/dsh/node_modules/.bin/dsh "$@"
EOF

WORKDIR /home/node

# App home and default CLI working directory.
RUN install -d -o node -g node /home/node/.botmux

USER node

ENV NODE_ENV=production
ENV SESSION_DATA_DIR=/home/node/.botmux/data
ENV HOME=/home/node
ENV WORKING_DIR=/home/node

# 用最终的非 root 身份校验二进制。
ARG DSH_VERSION=0.3.0-rc.4
RUN --network=none botmux --version \
    && botmux capabilities --json >/dev/null \
    && codex --version \
    && test "$(dsh --version)" = "$DSH_VERSION" \
    && dsh --profile botmux --from-default-profile sdk --dump-config >/dev/null \
    && python3 -I -c 'import celpy, yaml' \
    && jq --version && rg --version && /bin/ps --version && file --version

# Dashboard & web terminal proxy ports
EXPOSE 7891 8800

# botmux 二进制位于 /usr/local/bin。
CMD ["botmux", "start"]
