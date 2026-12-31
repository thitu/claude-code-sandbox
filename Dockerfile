FROM debian:trixie-slim

# Base tools Claude Code works well with (trixie ships git 2.47, which gh's
# credential helper needs to mark expiring tokens as non-cacheable)
RUN apt-get update && apt-get install -y --no-install-recommends \
  jq ripgrep openssh-client make dnsutils netcat-openbsd \
  ca-certificates curl gnupg git ripgrep less openssh-client jq procps sudo bash \
    && rm -rf /var/lib/apt/lists/*

# Use HTTPS + gh auth for GitHub inside the container; ~/.gitconfig keeps SSH.
# The symlink matches the gh path ~/.gitconfig's credential helper calls.
# Identity comes from build args so it stays out of the repo.
ARG GIT_NAME GIT_EMAIL GIT_SIGNINGKEY
RUN ln -sf /usr/local/bin/gh /usr/bin/gh \
 && git config --system url."https://github.com/".insteadOf "git@github.com:" \
 && git config --system user.name "${GIT_NAME:?pass --build-arg GIT_NAME}" \
 && git config --system user.email "${GIT_EMAIL:?pass --build-arg GIT_EMAIL}" \
 && git config --system user.signingkey "${GIT_SIGNINGKEY:?pass --build-arg GIT_SIGNINGKEY}" \
 && git config --system commit.gpgsign true \
 && git config --system tag.gpgsign true

# JDK 17 + 25 (Eclipse Temurin) and Maven
RUN install -d -m 0755 /etc/apt/keyrings \
 && codename="$(. /etc/os-release && echo "$VERSION_CODENAME")" \
 && curl -fsSL https://packages.adoptium.net/artifactory/api/gpg/key/public \
      | gpg --dearmor -o /etc/apt/keyrings/adoptium.gpg \
 && echo "deb [signed-by=/etc/apt/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb ${codename} main" \
      > /etc/apt/sources.list.d/adoptium.list \
 && apt-get update && apt-get install -y --no-install-recommends temurin-17-jdk temurin-25-jdk maven \
 && rm -rf /var/lib/apt/lists/* \
 && ln -s /usr/lib/jvm/temurin-17-jdk-* /usr/lib/jvm/jdk17 \
 && ln -s /usr/lib/jvm/temurin-25-jdk-* /usr/lib/jvm/jdk25
ENV JAVA_HOME=/usr/lib/jvm/jdk25 \
    PATH=/usr/lib/jvm/jdk25/bin:$PATH

# Node.js 24 LTS + pnpm
RUN curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key \
      | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg \
 && echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_24.x nodistro main" \
      > /etc/apt/sources.list.d/nodesource.list \
 && apt-get update && apt-get install -y --no-install-recommends nodejs \
 && npm i -g pnpm \
 && rm -rf /var/lib/apt/lists/*

# Non-root user (Claude Code refuses --dangerously-skip-permissions as root)
RUN useradd -m -s /bin/bash dev \
 && echo 'dev ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/dev

# Home is mounted from the here; fix ownership if needed, then hand off.
RUN printf '%s\n' '#!/bin/bash' \
      'sudo chown dev:dev /home/dev 2>/dev/null || true' \
      'exec "$@"' > /usr/local/bin/entrypoint.sh \
 && chmod +x /usr/local/bin/entrypoint.sh

ARG TZ=America/New_York
ENV TZ=${TZ}
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip less tzdata \
 && rm -rf /var/lib/apt/lists/* \
 && ln -sf "/usr/share/zoneinfo/${TZ}" /etc/localtime \
 && echo "${TZ}" > /etc/timezone

# kubectl
ARG KUBECTL_VERSION=1.38.0
RUN set -e; \
    ARCH="$(dpkg --print-architecture)"; \
    VER="v${KUBECTL_VERSION}"; \
    cd /tmp; \
    curl -fsSLO "https://dl.k8s.io/release/${VER}/bin/linux/${ARCH}/kubectl"; \
    echo "$(curl -fsSL "https://dl.k8s.io/release/${VER}/bin/linux/${ARCH}/kubectl.sha256")  kubectl" | sha256sum -c -; \
    install -m 0755 kubectl /usr/local/bin/kubectl; \
    rm kubectl

# GitHub CLI (checksum-verified)
ARG GH_VERSION=2.108.0
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    tarball="gh_${GH_VERSION}_linux_${arch}.tar.gz"; \
    base="https://github.com/cli/cli/releases/download/v${GH_VERSION}"; \
    tmp="$(mktemp -d)"; \
    curl -fsSL -o "$tmp/$tarball" "$base/$tarball"; \
    curl -fsSL -o "$tmp/checksums.txt" "$base/gh_${GH_VERSION}_checksums.txt"; \
    (cd "$tmp" && grep " $tarball\$" checksums.txt | sha256sum -c -); \
    tar -xzf "$tmp/$tarball" -C "$tmp"; \
    install -m 0755 "$tmp/gh_${GH_VERSION}_linux_${arch}/bin/gh" /usr/local/bin/gh; \
    rm -rf "$tmp"

# OSV-Scanner (checksum-verified)
ARG OSV_SCANNER_VERSION=2.8.1
RUN set -eux; \
    bin="osv-scanner_linux_$(dpkg --print-architecture)"; \
    base="https://github.com/google/osv-scanner/releases/download/v${OSV_SCANNER_VERSION}"; \
    tmp="$(mktemp -d)"; \
    curl -fsSL -o "$tmp/$bin" "$base/$bin"; \
    curl -fsSL -o "$tmp/sums" "$base/osv-scanner_SHA256SUMS"; \
    (cd "$tmp" && grep " $bin\$" sums | sha256sum -c -); \
    install -m 0755 "$tmp/$bin" /usr/local/bin/osv-scanner; \
    rm -rf "$tmp"

# Puppet Master (agent control plane)
ARG PM_VERSION=0.11.4
# Same check install.sh does (SHA-256 from the release manifest), without running a remote script.
RUN set -eux; \
    base="https://dl.puppet-master.xyz"; \
    target="$(uname -m)-unknown-linux-gnu"; \
    art="$(curl -fsSL "$base/v${PM_VERSION}/release.json" | jq -ec --arg t "$target" '.artifacts[$t]')"; \
    curl -fsSL -o /tmp/pm "$base/$(echo "$art" | jq -er .path)"; \
    echo "$(echo "$art" | jq -er .sha256)  /tmp/pm" | sha256sum -c -; \
    install -m 0755 /tmp/pm /usr/local/bin/pm; \
    rm /tmp/pm

# AWS CLI v2
ARG AWS_VERSION=2.44.11
# Signature checked against the AWS CLI Team key committed in this repo
# (fingerprint FB5D B77F D5C1 18B8 0511 ADA8 A631 0ACC 4672 475C; expires 2027-07-01, refresh from the AWS install docs).
COPY aws-cli.asc /tmp/aws-cli.asc
RUN url="https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m)-${AWS_VERSION}.zip" \
 && curl -fsSL "$url" -o /tmp/aws.zip \
 && curl -fsSL "$url.sig" -o /tmp/aws.zip.sig \
 && export GNUPGHOME="$(mktemp -d)" \
 && gpg --batch --import /tmp/aws-cli.asc \
 && gpg --batch --verify /tmp/aws.zip.sig /tmp/aws.zip \
 && rm -rf "$GNUPGHOME" /tmp/aws-cli.asc /tmp/aws.zip.sig \
 && unzip -q /tmp/aws.zip -d /tmp \
 && /tmp/aws/install \
 && rm -rf /tmp/aws /tmp/aws.zip

# Claude Code from Anthropic's signed apt repo (latest channel; "stable" lags behind).
# Installs to /usr/bin, so it survives mounting a folder over $HOME.
# Kept last, so bumping CLAUDE_VERSION only rebuilds this layer.
ARG CLAUDE_VERSION=
RUN curl -fsSL https://downloads.claude.ai/keys/claude-code.asc -o /etc/apt/keyrings/claude-code.asc \
 && echo "deb [signed-by=/etc/apt/keyrings/claude-code.asc] https://downloads.claude.ai/claude-code/apt/latest latest main" \
      > /etc/apt/sources.list.d/claude-code.list \
 && apt-get update && apt-get install -y "claude-code${CLAUDE_VERSION:+=$CLAUDE_VERSION}" \
 && rm -rf /var/lib/apt/lists/*

USER dev
ENV HOME=/home/dev

ENV CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
ENV DISABLE_TELEMETRY=1
ENV DO_NOT_TRACK=1

WORKDIR /work

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["claude"]
