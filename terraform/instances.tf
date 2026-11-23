data "yandex_compute_image" "ubuntu" {
  family = var.image_family
}

resource "yandex_compute_instance" "node" {
  for_each = local.node_defs

  name        = "${var.cluster_name}-${each.key}"
  hostname    = each.key
  description = "k3s ${each.value.role} node ${each.key}"
  platform_id = var.platform_id
  zone        = var.zone

  resources {
    cores         = var.vm_cores
    memory        = var.vm_memory
    core_fraction = var.vm_core_fraction
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      size     = var.disk_size_gb
      type     = var.disk_type
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.this.id
    nat                = true
    nat_ip_address     = var.use_static_public_ips ? try(yandex_vpc_address.node[each.key].external_ipv4_address[0].address, null) : null
    security_group_ids = [yandex_vpc_security_group.k3s.id]
  }

  # Yandex public Ubuntu images ignore the username in the ssh-keys metadata
  # and apply the key to the default "ubuntu" user. Use user-data cloud-config
  # to create the configured sudo user with the authorized key instead.
  metadata = {
    user-data = <<-EOT
      #cloud-config
      datasource:
        Ec2:
          strict_id: false
      users:
        - name: ${var.ssh_user}
          groups: [sudo]
          shell: /bin/bash
          sudo: ALL=(ALL) NOPASSWD:ALL
          ssh_authorized_keys:
            - "${trimspace(file(pathexpand(var.ssh_public_key_path)))}"
    EOT
  }

  scheduling_policy {
    preemptible = each.value.role == "server" ? var.server_preemptible : var.agent_preemptible
  }

  allow_stopping_for_update = true

  labels = {
    cluster = var.cluster_name
    role    = each.value.role
  }

  # The image family resolves to the latest image. Do not recreate running
  # nodes just because a newer image was published.
  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image_id]
  }
}
