resource "proxmox_download_file" "talos_image" {
  content_type = "import"
  datastore_id = var.image_datastore_id
  node_name    = var.proxmox_node_name
  file_name    = "talos-${var.talos_version}-nocloud-amd64.qcow2"
  url          = "https://factory.talos.dev/image/${var.talos_schematic_id}/${var.talos_version}/nocloud-amd64.qcow2"
}

resource "proxmox_virtual_environment_vm" "talos" {
  for_each = var.nodes

  name            = each.key
  node_name       = var.proxmox_node_name
  vm_id           = each.value.vm_id
  stop_on_destroy = true

  agent {
    enabled = true
  }

  cpu {
    cores = each.value.cores
    type  = "host"
  }

  memory {
    dedicated = each.value.memory_mb
  }

  disk {
    datastore_id = var.disk_datastore_id
    import_from  = proxmox_download_file.talos_image.id
    interface    = "scsi0"
    size         = each.value.disk_gb
  }

  network_device {
    bridge = var.bridge
  }

  operating_system {
    type = "l26"
  }

  initialization {
    datastore_id = var.disk_datastore_id

    dns {
      servers = var.dns_servers
    }

    ip_config {
      ipv4 {
        address = "${each.value.ip}/${var.network_prefix}"
        gateway = var.gateway
      }
    }
  }
}
