locals {
  # One control plane and a configurable number of agents. Host aliases match
  # the names used by the Ansible inventory (cp1, w1, w2, ...).
  node_defs = merge(
    {
      cp1 = {
        role = "server"
      }
    },
    {
      for i in range(var.agent_count) : "w${i + 1}" => {
        role = "agent"
      }
    }
  )

  nodes_with_ips = {
    for name, node in local.node_defs : name => merge(node, {
      public_ip  = yandex_compute_instance.node[name].network_interface[0].nat_ip_address
      private_ip = yandex_compute_instance.node[name].network_interface[0].ip_address
    })
  }

  server_name       = "cp1"
  server_public_ip  = local.nodes_with_ips[local.server_name].public_ip
  server_private_ip = local.nodes_with_ips[local.server_name].private_ip

  # Reuse the common Ansible variables from the sample inventory so there is a
  # single source of truth for k3s, Calico and ingress-nginx settings.
  sample_inventory = yamldecode(file("${path.module}/../inventory/sample.yml"))
  sample_vars      = local.sample_inventory.k3s_cluster.vars

  inventory_vars = merge(local.sample_vars, {
    ansible_user                 = var.ssh_user
    ansible_ssh_private_key_file = pathexpand(var.ssh_private_key_path)
    argocd_admin_password        = var.argocd_admin_password
    argocd_repo_url              = var.argocd_repo_url
    argocd_repo_username         = var.argocd_repo_username
    argocd_repo_password         = var.argocd_repo_password

    # Nodes talk to the API over the private network; the public address is
    # added to tls-san so kubectl can still be used from outside the VPC.
    api_endpoint = local.server_private_ip

    server_config_yaml = <<-EOT
      cluster-cidr: 10.42.0.0/16
      service-cidr: 10.43.0.0/16
      flannel-backend: none
      disable-network-policy: true
      disable:
        - traefik
      node-ip: "{{ private_ip }}"
      tls-san:
        - "{{ private_ip }}"
        - "${local.server_public_ip}"
    EOT

    agent_config_yaml = <<-EOT
      node-ip: "{{ private_ip }}"
    EOT
  })

  inventory = {
    k3s_cluster = {
      children = {
        server = {
          hosts = {
            for name, node in local.nodes_with_ips : name => {
              ansible_host = node.public_ip
              private_ip   = node.private_ip
            } if node.role == "server"
          }
        }
        agent = {
          hosts = {
            for name, node in local.nodes_with_ips : name => {
              ansible_host = node.public_ip
              private_ip   = node.private_ip
            } if node.role == "agent"
          }
        }
      }
      vars = local.inventory_vars
    }
  }
}
