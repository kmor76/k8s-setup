resource "yandex_vpc_network" "this" {
  name        = var.network_name
  description = "Network for the ${var.cluster_name} k3s cluster"
}

resource "yandex_vpc_subnet" "this" {
  name           = var.subnet_name
  description    = "Subnet for the ${var.cluster_name} k3s cluster"
  zone           = var.zone
  network_id     = yandex_vpc_network.this.id
  v4_cidr_blocks = [var.subnet_cidr]
}

resource "yandex_vpc_address" "node" {
  for_each = var.use_static_public_ips ? local.node_defs : tomap({})

  name        = "${var.cluster_name}-${each.key}-ip"
  description = "Static public IP for ${var.cluster_name}-${each.key}"

  # Keep reserved static addresses from being deleted by `terraform destroy`,
  # so the cluster IPs do not quietly change on teardown/recreate. Unset this
  # (or remove the address) explicitly when you want to release the IP.
  deletion_protection = true

  external_ipv4_address {
    zone_id = var.zone
  }
}
