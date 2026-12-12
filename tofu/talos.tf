locals {
  controlplane_nodes = { for k, v in var.nodes : k => v if v.role == "controlplane" }
  controlplane_ips   = [for k in sort(keys(local.controlplane_nodes)) : local.controlplane_nodes[k].ip]
  all_ips            = [for k in sort(keys(var.nodes)) : var.nodes[k].ip]
  bootstrap_ip       = local.controlplane_ips[0]
  cluster_endpoint   = "https://${local.bootstrap_ip}:6443"
  installer_image    = "factory.talos.dev/nocloud-installer/${var.talos_schematic_id}:${var.talos_version}"
  common_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "UnattendedInstallConfig"
    installer = {
      image = local.installer_image
    }
    provisioning = {
      diskSelector = {
        match = "disk.dev_path == \"/dev/sda\""
      }
      wipe = false
    }
  })
  allow_cp_scheduling_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeNodeConfig"
    labels = {
      "node.kubernetes.io/exclude-from-external-load-balancers" = {
        "$patch" = "delete"
      }
    }
    taints = {
      "node-role.kubernetes.io/control-plane" = {
        "$patch" = "delete"
      }
    }
  })
  cp_patches = concat(
    [local.common_patch],
    var.allow_scheduling_on_control_planes ? [local.allow_cp_scheduling_patch] : []
  )
}

resource "talos_machine_secrets" "this" {}

data "talos_machine_configuration" "controlplane" {
  cluster_name     = var.cluster_name
  cluster_endpoint = local.cluster_endpoint
  machine_type     = "controlplane"
  machine_secrets  = talos_machine_secrets.this.machine_secrets
  config_patches   = local.cp_patches
}

data "talos_machine_configuration" "worker" {
  cluster_name     = var.cluster_name
  cluster_endpoint = local.cluster_endpoint
  machine_type     = "worker"
  machine_secrets  = talos_machine_secrets.this.machine_secrets
  config_patches   = [local.common_patch]
}

data "talos_client_configuration" "this" {
  cluster_name         = var.cluster_name
  client_configuration = talos_machine_secrets.this.client_configuration
  endpoints            = local.controlplane_ips
  nodes                = local.all_ips
}

resource "talos_machine_configuration_apply" "nodes" {
  for_each   = var.nodes
  depends_on = [proxmox_virtual_environment_vm.talos]

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = each.value.role == "controlplane" ? data.talos_machine_configuration.controlplane.machine_configuration : data.talos_machine_configuration.worker.machine_configuration
  node                        = each.value.ip
  endpoint                    = each.value.ip
  config_patches = [
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "HostnameConfig"
      auto       = "off"
      hostname   = each.key
    })
  ]
}

resource "talos_machine_bootstrap" "this" {
  depends_on = [talos_machine_configuration_apply.nodes]

  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.bootstrap_ip
  endpoint             = local.bootstrap_ip
}

resource "talos_cluster_kubeconfig" "this" {
  depends_on = [talos_machine_bootstrap.this]

  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.bootstrap_ip
  endpoint             = local.bootstrap_ip
}

resource "local_sensitive_file" "talosconfig" {
  content         = data.talos_client_configuration.this.talos_config
  filename        = "${path.module}/../out/talosconfig"
  file_permission = "0600"
}

resource "local_sensitive_file" "kubeconfig" {
  content         = talos_cluster_kubeconfig.this.kubeconfig_raw
  filename        = "${path.module}/../out/kubeconfig"
  file_permission = "0600"
}
