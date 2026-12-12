FROM debian:trixie-slim
ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl gnupg xorriso squashfs-tools p7zip-full \
    && rm -rf /var/lib/apt/lists/*

# Install proxmox-auto-install-assistant from the Proxmox VE 9 (trixie) repository.
RUN set -eu; \
    install -d -m 0755 /usr/share/keyrings; \
    curl -fsSL https://enterprise.proxmox.com/debian/proxmox-release-trixie.gpg -o /usr/share/keyrings/proxmox-release-trixie.gpg; \
    echo "deb [signed-by=/usr/share/keyrings/proxmox-release-trixie.gpg] http://download.proxmox.com/debian/pve trixie pve-no-subscription" > /etc/apt/sources.list.d/pve-no-subscription.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends proxmox-auto-install-assistant; \
    rm -rf /var/lib/apt/lists/*

ENTRYPOINT ["/usr/bin/env"]
