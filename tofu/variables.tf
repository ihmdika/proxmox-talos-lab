variable "proxmox_endpoint" {
  type        = string
  description = "Proxmox API endpoint, e.g. https://192.168.50.10:8006/"
}

variable "proxmox_api_token" {
  type        = string
  description = "Proxmox API token in the form user@realm!token=secret"
  sensitive   = true
}

variable "proxmox_insecure" {
  type        = bool
  description = "Disable TLS verification for the Proxmox API."
  default     = true
}

variable "proxmox_node_name" {
  type        = string
  description = "Target Proxmox VE node name."
  default     = "pve"
}

variable "image_datastore_id" {
  type        = string
  description = "Proxmox datastore with 'import' content enabled for Talos disk images."
  default     = "local"
}

variable "disk_datastore_id" {
  type        = string
  description = "Proxmox datastore for VM disks and cloud-init drives."
  default     = "local-lvm"
}

variable "bridge" {
  type        = string
  description = "Proxmox bridge attached to the Talos VMs."
  default     = "vmbr0"
}

variable "cluster_name" {
  type        = string
  description = "Talos Kubernetes cluster name."
  default     = "talos-lab"
}

variable "talos_version" {
  type        = string
  description = "Talos Linux release version."
  default     = "v1.14.8"
}

variable "talos_schematic_id" {
  type        = string
  description = "Talos Image Factory schematic ID (defaults to qemu-guest-agent)."
  default     = "ce4c980550dd2ab1b17bbf2b08801c7eb59418eafe8f279833297925d67c7515"
}

variable "network_prefix" {
  type        = number
  description = "CIDR prefix length for Talos node static IPs."
  default     = 24
}

variable "gateway" {
  type        = string
  description = "Default gateway IPv4 address for Talos nodes."
  default     = "192.168.50.1"
}

variable "dns_servers" {
  type        = list(string)
  description = "DNS resolvers configured via cloud-init."
  default     = ["1.1.1.1"]
}

variable "allow_scheduling_on_control_planes" {
  type        = bool
  description = "Allow Kubernetes pods to schedule on control-plane nodes."
  default     = true
}

variable "nodes" {
  type = map(object({
    role      = string
    vm_id     = number
    ip        = string
    cores     = optional(number, 2)
    memory_mb = optional(number, 4096)
    disk_gb   = optional(number, 40)
  }))
  description = "Talos cluster VMs keyed by hostname."
  default = {
    talos-cp1 = {
      role  = "controlplane"
      vm_id = 200
      ip    = "192.168.50.20"
    }
  }

  validation {
    condition     = alltrue([for n in values(var.nodes) : contains(["controlplane", "worker"], n.role)])
    error_message = "Each node role must be 'controlplane' or 'worker'."
  }

  validation {
    condition     = length([for n in values(var.nodes) : n if n.role == "controlplane"]) >= 1
    error_message = "At least one controlplane node is required."
  }
}
