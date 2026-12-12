# Proxmox Talos Lab

Declarative OpenTofu stack that downloads a pre-built Talos Linux `nocloud` `qcow2` image directly onto Proxmox VE, provisions VMs with static cloud-init networking, bootstraps Kubernetes, and writes `out/talosconfig` and `out/kubeconfig`.

Requires OpenTofu 1.13.0 or newer and a Proxmox VE host with `import` content enabled on the target image datastore (`local` by default).

## Quick start

If you already have a Proxmox VE host:

```sh
cp tofu/terraform.tfvars.example tofu/terraform.tfvars
# Set proxmox_endpoint, proxmox_api_token, and nodes
make up
make status
```

To spin up a local Proxmox VE 9 VM under libvirt/KVM first on a Linux host (requires Docker or Podman, `virsh`, `virt-install`, and `qemu-img`):

```sh
make host-up
make up
make status
```

`make host-up` installs Proxmox unattended and writes `tofu/proxmox.auto.tfvars` with the generated API token.

## Multi-node clusters

Edit `nodes` in `tofu/terraform.tfvars` to add control-plane or worker nodes. Each entry takes `role` (`controlplane` or `worker`), `vm_id`, `ip`, and optional `cores`, `memory_mb`, and `disk_gb`:

```hcl
allow_scheduling_on_control_planes = false

nodes = {
  talos-cp1 = { role = "controlplane", vm_id = 200, ip = "192.168.50.20" }
  talos-cp2 = { role = "controlplane", vm_id = 201, ip = "192.168.50.21" }
  talos-cp3 = { role = "controlplane", vm_id = 202, ip = "192.168.50.22" }
  talos-w1  = { role = "worker", vm_id = 210, ip = "192.168.50.30", memory_mb = 8192 }
}
```

## Commands

| Command | Action |
| --- | --- |
| `make up` | Initialize OpenTofu, provision Talos VMs on Proxmox, bootstrap Kubernetes, and export configs. |
| `make down` | Destroy the OpenTofu-managed Talos VMs and cluster resources. |
| `make status` | List Kubernetes nodes using `out/kubeconfig`. |
| `make host-up` | Provision a local Proxmox VE 9 VM under libvirt and write `tofu/proxmox.auto.tfvars`. |
| `make host-clean` | Destroy the local Proxmox VM, libvirt network, local OpenTofu state, and files under `out/` (set `NUKE_ISOS=1` to delete downloaded ISOs). |
| `make lint` | Check shell syntax, `shellcheck`, and `tofu fmt`. |

## Project layout

- `tofu/`: OpenTofu configuration (`bpg/proxmox`, `siderolabs/talos`, `hashicorp/local`) and `terraform.tfvars.example`.
- `scripts/proxmox-host.sh`: optional helper that creates a local Proxmox VE VM under libvirt.
- `scripts/docker/pve-auto-assistant/`: container image used to bake `configs/proxmox/answers.toml.tmpl` into an unattended Proxmox ISO.
- `configs/proxmox/`: unattended Proxmox installer template.

## Outputs

- `out/kubeconfig`
- `out/talosconfig`
