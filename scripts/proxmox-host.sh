#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

if [[ -f "${REPO_ROOT}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${REPO_ROOT}/.env"
  set +a
fi

: "${LIBVIRT_URI:=qemu:///system}"
: "${LAB_NET_NAME:=lab-net}"
: "${LAB_NET_CIDR:=192.168.50.0/24}"
: "${LAB_NET_GATEWAY:=192.168.50.1}"
: "${LAB_NET_DHCP_START:=192.168.50.100}"
: "${LAB_NET_DHCP_END:=192.168.50.199}"
: "${PROXMOX_VM_NAME:=proxmox-ve}"
: "${PROXMOX_VM_VCPUS:=4}"
: "${PROXMOX_VM_RAM_MB:=8192}"
: "${PROXMOX_VM_DISK_GB:=128}"
: "${PROXMOX_VM_MAC:=52:54:00:50:00:10}"
: "${PROXMOX_IP:=192.168.50.10}"
: "${PROXMOX_NODE_NAME:=pve}"
: "${PROXMOX_SSH_KEY:=${HOME}/.ssh/id_ed25519}"
: "${PROXMOX_ISO_URL:=https://download.proxmox.com/iso/proxmox-ve_9.3-1.iso}"
: "${PROXMOX_ISO_PATH:=isos/proxmox-ve.iso}"
: "${PROXMOX_AUTO_ISO_PATH:=out/proxmox-ve-auto.iso}"
: "${PVE_FQDN:=pve.lab.local}"
: "${PVE_COUNTRY:=ca}"
: "${PVE_TIMEZONE:=UTC}"
: "${PVE_KEYBOARD:=en-us}"
: "${PVE_MAILTO:=root@localhost}"
: "${PVE_INSTALL_DISK:=vda}"
: "${PVE_FILESYSTEM:=ext4}"
: "${PVE_DNS:=1.1.1.1}"
: "${PVE_TF_USER:=terraform@pam}"
: "${PVE_TF_TOKEN_NAME:=provider}"
: "${WAIT_TIMEOUT_SECONDS:=1800}"

SSH_KEY="${PROXMOX_SSH_KEY/#\~/${HOME}}"
KNOWN_HOSTS="${REPO_ROOT}/out/known_hosts"
log() { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

ssh_pve() {
  mkdir -p "${REPO_ROOT}/out" && touch "$KNOWN_HOSTS"
  local cmd
  printf -v cmd '%q ' "$@"
  ssh -i "$SSH_KEY" -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$KNOWN_HOSTS" "root@${PROXMOX_IP}" "${cmd% }"
}

wait_tcp() {
  local port="$1" start; start="$(date +%s)"
  until (echo >/dev/tcp/"$PROXMOX_IP"/"$port") >/dev/null 2>&1; do
    (( $(date +%s) - start < WAIT_TIMEOUT_SECONDS )) || die "Timed out waiting for ${PROXMOX_IP}:${port}"
    if [[ "$port" == "22" && "$(virsh -c "$LIBVIRT_URI" domstate "$PROXMOX_VM_NAME" 2>/dev/null | tr -d '[:space:]')" == "shutoff" ]]; then
      log "Starting ${PROXMOX_VM_NAME} after installation"
      virsh -c "$LIBVIRT_URI" start "$PROXMOX_VM_NAME" >/dev/null 2>&1 || true
    fi
    sleep 5
  done
}

cmd_up() {
  [[ -e /dev/kvm ]] || die "/dev/kvm not found"
  for c in virsh virt-install qemu-img ssh ssh-keygen curl jq openssl python3; do
    command -v "$c" >/dev/null 2>&1 || die "Missing command: $c"
  done
  local rt; rt="$(command -v docker || command -v podman || true)"
  [[ -n "$rt" ]] || die "Install Docker or Podman"
  [[ -f "$SSH_KEY" ]] || die "Missing SSH key: $SSH_KEY"

  mkdir -p "${REPO_ROOT}/isos" "${REPO_ROOT}/out/pve" "${REPO_ROOT}/out/disks"
  [[ -f "$PROXMOX_ISO_PATH" ]] || { log "Downloading Proxmox ISO"; curl -fL --retry 3 "$PROXMOX_ISO_URL" -o "${PROXMOX_ISO_PATH}.tmp" && mv "${PROXMOX_ISO_PATH}.tmp" "$PROXMOX_ISO_PATH"; }

  if ! virsh -c "$LIBVIRT_URI" net-info "$LAB_NET_NAME" >/dev/null 2>&1; then
    local mask; mask="$(python3 -c 'import ipaddress,sys; print(ipaddress.ip_network(sys.argv[1], strict=False).netmask)' "$LAB_NET_CIDR")"
    cat >"${REPO_ROOT}/out/libvirt-network.xml" <<EOF
<network>
  <name>${LAB_NET_NAME}</name><forward mode="nat"/>
  <bridge name="virbr-${LAB_NET_NAME}" stp="on" delay="0"/>
  <ip address="${LAB_NET_GATEWAY}" netmask="${mask}">
    <dhcp><range start="${LAB_NET_DHCP_START}" end="${LAB_NET_DHCP_END}"/>
      <host mac="${PROXMOX_VM_MAC}" name="${PROXMOX_VM_NAME}" ip="${PROXMOX_IP}"/></dhcp>
  </ip>
</network>
EOF
    virsh -c "$LIBVIRT_URI" net-define "${REPO_ROOT}/out/libvirt-network.xml"
  fi
  virsh -c "$LIBVIRT_URI" net-autostart "$LAB_NET_NAME" >/dev/null 2>&1 || true
  virsh -c "$LIBVIRT_URI" net-start "$LAB_NET_NAME" >/dev/null 2>&1 || true

  if [[ ! -f "$PROXMOX_AUTO_ISO_PATH" ]]; then
    local pw="${PVE_ROOT_PASSWORD:-}"
    [[ -n "$pw" || ! -f out/pve/root_password.txt ]] || pw="$(<out/pve/root_password.txt)"
    [[ -n "$pw" ]] || pw="$(openssl rand -base64 24)"
    (umask 077; printf '%s\n' "$pw" >out/pve/root_password.txt)
    export PVE_ROOT_PASSWORD="$pw" PVE_ROOT_SSH_KEY
    PVE_ROOT_SSH_KEY="$(ssh-keygen -y -f "$SSH_KEY")"
    export PVE_FQDN PVE_MAILTO PVE_COUNTRY PVE_TIMEZONE PVE_KEYBOARD PVE_INSTALL_DISK PVE_FILESYSTEM PVE_DNS
    export PVE_NETWORK_SOURCE="from-answer" PVE_CIDR="${PROXMOX_IP}/${LAB_NET_CIDR#*/}" PVE_GATEWAY="$LAB_NET_GATEWAY"
    python3 -c 'import os,re,sys; s=open(sys.argv[1]).read(); open(sys.argv[2],"w").write(re.sub(r"\{\{([A-Za-z0-9_]+)\}\}", lambda m: os.environ.get(m.group(1),""), s))' \
      configs/proxmox/answers.toml.tmpl out/pve/answers.toml
    "$rt" image inspect pve-auto-assistant:latest >/dev/null 2>&1 || "$rt" build -t pve-auto-assistant:latest scripts/docker/pve-auto-assistant >/dev/null
    "$rt" run --rm -v "${REPO_ROOT}:/work" -w /work pve-auto-assistant:latest \
      proxmox-auto-install-assistant prepare-iso --fetch-from iso --answer-file /work/out/pve/answers.toml --output "/work/${PROXMOX_AUTO_ISO_PATH}" "/work/${PROXMOX_ISO_PATH}"
  fi

  local disk="out/disks/${PROXMOX_VM_NAME}.qcow2"
  if ! virsh -c "$LIBVIRT_URI" dominfo "$PROXMOX_VM_NAME" >/dev/null 2>&1; then
    [[ -f "$disk" ]] || qemu-img create -f qcow2 "$disk" "${PROXMOX_VM_DISK_GB}G" >/dev/null
    if command -v setfacl >/dev/null 2>&1 && id libvirt-qemu >/dev/null 2>&1; then
      setfacl -m u:libvirt-qemu:--x "$HOME" || true
      setfacl -m u:libvirt-qemu:rwX -m d:u:libvirt-qemu:rwX out/ out/disks || true
      setfacl -m u:libvirt-qemu:rw "$disk" || true
    fi
    local osv="debian12"; virt-install --osinfo list 2>/dev/null | grep -qE '^debian13([[:space:],]|$)' && osv="debian13"
    virt-install --connect "$LIBVIRT_URI" --name "$PROXMOX_VM_NAME" --memory "$PROXMOX_VM_RAM_MB" --vcpus "$PROXMOX_VM_VCPUS" \
      --cpu host-passthrough --os-variant "$osv" --disk "path=${REPO_ROOT}/${disk},format=qcow2,bus=virtio,cache=none" \
      --cdrom "${REPO_ROOT}/${PROXMOX_AUTO_ISO_PATH}" --network "network=${LAB_NET_NAME},mac=${PROXMOX_VM_MAC},model=virtio,trustGuestRxFilters=yes" \
      --graphics spice --rng /dev/urandom --noautoconsole
  else
    virsh -c "$LIBVIRT_URI" start "$PROXMOX_VM_NAME" >/dev/null 2>&1 || true
  fi

  log "Waiting for Proxmox SSH and API on ${PROXMOX_IP}"
  wait_tcp 22
  local start code=""
  start="$(date +%s)"
  until ssh_pve true >/dev/null 2>&1; do
    (( $(date +%s) - start < WAIT_TIMEOUT_SECONDS )) || die "Timed out waiting for SSH access to ${PROXMOX_IP}"
    ssh-keygen -f "$KNOWN_HOSTS" -R "$PROXMOX_IP" >/dev/null 2>&1 || true
    sleep 5
  done
  wait_tcp 8006
  start="$(date +%s)"
  while true; do
    code="$(curl -k -sS --connect-timeout 3 --max-time 8 -o /dev/null -w '%{http_code}' "https://${PROXMOX_IP}:8006/api2/json/version" 2>/dev/null || true)"
    [[ -n "$code" && "$code" != "000" ]] && break
    (( $(date +%s) - start < WAIT_TIMEOUT_SECONDS )) || die "Timed out waiting for Proxmox API on ${PROXMOX_IP}:8006"
    sleep 2
  done

  ssh_pve bash -s <<'EOF'
set -euo pipefail
. /etc/os-release
code="${VERSION_CODENAME:-trixie}"
echo "deb http://download.proxmox.com/debian/pve ${code} pve-no-subscription" >/etc/apt/sources.list.d/pve-no-subscription.list
[[ -f /etc/apt/sources.list.d/pve-enterprise.list ]] && sed -i -E 's|^([[:space:]]*)deb|\1# deb|g' /etc/apt/sources.list.d/pve-enterprise.list || true
[[ -f /etc/apt/sources.list.d/pve-enterprise.sources ]] && sed -i -E 's|^[[:space:]]*Enabled:.*|Enabled: no|i' /etc/apt/sources.list.d/pve-enterprise.sources || true
pvesm set local --content iso,vztmpl,backup,import >/dev/null
EOF

  if [[ ! -f tofu/proxmox.auto.tfvars ]]; then
    local json tok
    json="$(ssh_pve bash -s -- "$PVE_TF_USER" "$PVE_TF_TOKEN_NAME" <<'EOF'
set -euo pipefail
user="$1"
token="$2"
pveum user list --noborder --noheader | awk '{print $1}' | grep -qx "$user" || pveum useradd "$user" >/dev/null
pveum aclmod / -user "$user" -role Administrator >/dev/null
pveum user token list "$user" --noborder --noheader 2>/dev/null | awk '{print $1}' | grep -qx "$token" && pveum user token delete "$user" "$token" >/dev/null || true
pveum user token add "$user" "$token" --privsep 0 --output-format json
EOF
)"
    tok="$(printf '%s' "$json" | jq -r '(."full-tokenid" // .tokenid) + "=" + .value')"
    (umask 077; cat >tofu/proxmox.auto.tfvars <<EOF
proxmox_endpoint  = "https://${PROXMOX_IP}:8006/"
proxmox_api_token = "${tok}"
proxmox_node_name = "${PROXMOX_NODE_NAME}"
proxmox_insecure  = true
EOF
    )
  fi
  log "Proxmox ready at https://${PROXMOX_IP}:8006/ (run: make up)"
}

cmd_clean() {
  virsh -c "$LIBVIRT_URI" destroy "$PROXMOX_VM_NAME" >/dev/null 2>&1 || true
  virsh -c "$LIBVIRT_URI" undefine "$PROXMOX_VM_NAME" >/dev/null 2>&1 || true
  virsh -c "$LIBVIRT_URI" net-destroy "$LAB_NET_NAME" >/dev/null 2>&1 || true
  virsh -c "$LIBVIRT_URI" net-undefine "$LAB_NET_NAME" >/dev/null 2>&1 || true
  find out -mindepth 1 ! -name '.keep' -delete 2>/dev/null || true
  rm -f tofu/proxmox.auto.tfvars tofu/terraform.tfstate*
  [[ "${NUKE_ISOS:-0}" == "1" ]] && rm -f isos/*.iso isos/*.img || true
  log "Host clean complete."
}

case "${1:-}" in
  up) cmd_up ;;
  clean) cmd_clean ;;
  *) echo "Usage: $0 {up|clean}" >&2; exit 1 ;;
esac
