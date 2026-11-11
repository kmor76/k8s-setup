output "nodes" {
  description = "Public and private addresses of all cluster nodes."
  value = {
    for name, node in local.nodes_with_ips : name => {
      role       = node.role
      public_ip  = node.public_ip
      private_ip = node.private_ip
      ssh        = "ssh ${var.ssh_user}@${node.public_ip}"
    }
  }
}

output "server_public_ip" {
  description = "Public IP of the control-plane node."
  value       = local.server_public_ip
}

output "agent_public_ips" {
  description = "Public IPs of the agent nodes."
  value = {
    for name, node in local.nodes_with_ips : name => node.public_ip if node.role == "agent"
  }
}

output "inventory_file" {
  description = "Path to the generated Ansible inventory."
  value       = local_file.inventory.filename
}
