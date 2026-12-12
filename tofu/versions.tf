terraform {
  required_version = ">= 1.13.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = ">= 0.125.2, < 1.0.0"
    }
    talos = {
      source  = "siderolabs/talos"
      version = ">= 0.12.0, < 1.0.0"
    }
    local = {
      source  = "hashicorp/local"
      version = ">= 2.9.1, < 3.0.0"
    }
  }
}
