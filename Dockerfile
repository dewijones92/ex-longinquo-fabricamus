FROM node:24-bookworm-slim@sha256:57701ab7c5e907b8a28c043c4ae5dad66156fc2016bc05602f07d688cf2c0202 AS base
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

FROM base AS download
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl \
  && rm -rf /var/lib/apt/lists/*
WORKDIR /work

FROM download AS t3
ARG TARGETARCH
ARG T3CODE_VERSION=0.1.17
RUN case "$TARGETARCH" in \
    amd64) arch=x64 ;; \
    arm64) arch=arm64 ;; \
    *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
  esac; \
  name="t3-${T3CODE_VERSION}-linux-${arch}"; \
  release="https://github.com/pingdotgg/t3code/releases/download/v${T3CODE_VERSION}"; \
  curl -fsSL --retry 3 -o "${name}.tar.gz" "${release}/${name}.tar.gz"; \
  curl -fsSL --retry 3 -o SHA256SUMS "${release}/SHA256SUMS"; \
  grep -F "  ${name}.tar.gz" SHA256SUMS | sha256sum --check --strict -; \
  mkdir /out; \
  tar -xzf "${name}.tar.gz" --no-same-owner -C /out; \
  mv "/out/${name}" /out/t3

FROM download AS claude
ARG TARGETARCH
ARG CLAUDE_CODE_VERSION=2.1.357
RUN case "$TARGETARCH" in \
    amd64) arch=x64 ;; \
    arm64) arch=arm64 ;; \
    *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
  esac; \
  npm install --prefix=/work --no-save --ignore-scripts --no-audit --no-fund \
    "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}"; \
  install -D -m 0755 "/work/node_modules/@anthropic-ai/claude-code-linux-${arch}/claude" /out/claude

FROM download AS agy
ARG TARGETARCH
ARG AGY_X64_VERSION=1.6.3
ARG AGY_X64_SHA256=1896de6a1430d1d3d2441dacba76750fa1c525186acb7bdba4fd1a17d727417d
ARG AGY_ARM64_VERSION=1.6.3
ARG AGY_ARM64_SHA256=5706f8bdf8214035790e93fd4c334a330c139fe1b1812ec56eb41c0d322e6fac
RUN if [ "$AGY_X64_VERSION" != "$AGY_ARM64_VERSION" ]; then \
    echo "Antigravity versions differ: x64 $AGY_X64_VERSION, arm64 $AGY_ARM64_VERSION" >&2; exit 1; \
  fi; \
  case "$TARGETARCH" in \
    amd64) arch=x64; sha256="$AGY_X64_SHA256" ;; \
    arm64) arch=arm64; sha256="$AGY_ARM64_SHA256" ;; \
    *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
  esac; \
  name="agy_cli_linux_${arch}.tar.gz"; \
  curl -fsSL --retry 3 -o "$name" \
    "https://github.com/google-antigravity/antigravity-cli/releases/download/${AGY_X64_VERSION}/${name}"; \
  echo "${sha256}  ${name}" | sha256sum --check --strict -; \
  tar -xzf "$name" --no-same-owner antigravity; \
  install -D -m 0755 antigravity /out/agy

FROM download AS freezer
ARG CLAUDE_TOOLS_SHA=00051265e32b9156767bafd5544d891ee6b05b2c
RUN curl -fsSL --retry 3 -o claude-tools.tar.gz \
    "https://github.com/dewijones92/claude-tools/archive/${CLAUDE_TOOLS_SHA}.tar.gz"; \
  mkdir -p /out/claude-tools; \
  tar -xzf claude-tools.tar.gz --no-same-owner --strip-components=1 -C /out/claude-tools; \
  test -f /out/claude-tools/claude-usage-monitor.ts; \
  printf '%s\n' "$CLAUDE_TOOLS_SHA" > /out/claude-tools/VERSION

FROM base AS runtime
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl \
  && curl -fsSL --retry 3 -o /usr/share/keyrings/githubcli-archive-keyring.gpg \
    https://cli.github.com/packages/githubcli-archive-keyring.gpg \
  && chmod 0644 /usr/share/keyrings/githubcli-archive-keyring.gpg \
  && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    > /etc/apt/sources.list.d/github-cli.list \
  && apt-get update \
  && apt-get install -y --no-install-recommends \
    file \
    fontconfig \
    fonts-liberation \
    fonts-noto-cjk \
    fonts-noto-color-emoji \
    gh \
    git \
    jq \
    less \
    libasound2 \
    libatk-bridge2.0-0 \
    libatk1.0-0 \
    libatspi2.0-0 \
    libdbus-1-3 \
    libgbm1 \
    libglib2.0-0 \
    libnss3 \
    libxcomposite1 \
    libxdamage1 \
    libxext6 \
    libxfixes3 \
    libxkbcommon0 \
    libxrandr2 \
    openssh-client \
    poppler-utils \
    procps \
    python3 \
    python3-pip \
    python3-venv \
    ripgrep \
    sqlite3 \
    tini \
    unzip \
  && rm -rf /var/lib/apt/lists/*
RUN usermod --login dewi --home /home/dewi --move-home node \
  && groupmod --new-name dewi node \
  && install -d -o dewi -g dewi /var/lib/ex-longinquo \
  && ln -s /opt/t3/t3 /usr/local/bin/t3 \
  && ln -s /opt/ex-longinquo/bin/review-pr.sh /usr/local/bin/review-pr \
  && ln -s /opt/ex-longinquo/bin/on-pi.sh /usr/local/bin/on-pi \
  && ln -s /opt/ex-longinquo/bin/unlock-pi.sh /usr/local/bin/unlock-pi
COPY --link --from=t3 /out/t3 /opt/t3
COPY --link --from=claude /out/claude /usr/local/bin/claude
COPY --link --from=agy /out/agy /usr/local/bin/agy
COPY --link --from=freezer /out/claude-tools /opt/claude-tools
COPY --link agents/AGENTS.md agents/antigravity-hooks.json /opt/ex-longinquo/agents/
COPY --link agents/claude-managed-settings.json /etc/claude-code/managed-settings.json
COPY --link container/ /opt/ex-longinquo/bin/
ENV HOME=/home/dewi \
  USER=dewi \
  SHELL=/bin/bash \
  LANG=C.UTF-8 \
  DISABLE_AUTOUPDATER=1 \
  DISABLE_UPDATES=1 \
  AGY_CLI_DISABLE_AUTO_UPDATE=true \
  T3CODE_TELEMETRY_ENABLED=false \
  T3CODE_NO_BROWSER=true
USER 1000:1000
WORKDIR /home/dewi
EXPOSE 3773
HEALTHCHECK --interval=30s --timeout=15s --start-period=180s --retries=3 \
  CMD ["/opt/ex-longinquo/bin/healthcheck.sh"]
ENTRYPOINT ["/usr/bin/tini", "--", "/opt/ex-longinquo/bin/entrypoint.sh"]
