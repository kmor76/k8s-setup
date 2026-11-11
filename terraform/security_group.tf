resource "yandex_vpc_security_group" "k3s" {
  name        = "${var.cluster_name}-sg"
  description = "Security group for the ${var.cluster_name} k3s cluster"
  network_id  = yandex_vpc_network.this.id

  ingress {
    description       = "All traffic between cluster nodes"
    protocol          = "ANY"
    predefined_target = "self_security_group"
  }

  ingress {
    description    = "SSH"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = var.allowed_ssh_cidrs
  }

  ingress {
    description    = "k3s API"
    protocol       = "TCP"
    port           = 6443
    v4_cidr_blocks = var.allowed_api_cidrs
  }

  ingress {
    description    = "Ingress HTTP NodePort"
    protocol       = "TCP"
    port           = 30080
    v4_cidr_blocks = var.allowed_nodeport_cidrs
  }

  ingress {
    description    = "Ingress HTTPS NodePort"
    protocol       = "TCP"
    port           = 30443
    v4_cidr_blocks = var.allowed_nodeport_cidrs
  }

  ingress {
    description    = "ArgoCD UI NodePort"
    protocol       = "TCP"
    port           = local.sample_vars["argocd_server_nodeport"]
    v4_cidr_blocks = var.allowed_nodeport_cidrs
  }

  egress {
    description    = "Allow all outbound traffic"
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}
