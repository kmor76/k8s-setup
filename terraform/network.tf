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

  external_ipv4_address {
    zone_id = var.zone
  }
}
