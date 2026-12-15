variable "cloud_id" {
  description = "Yandex Cloud ID. If null, YC_CLOUD_ID is used."
  type        = string
  default     = null
}

variable "folder_id" {
  description = "Yandex Cloud folder ID. If null, YC_FOLDER_ID is used."
  type        = string
  default     = null
}

variable "zone" {
  description = "Availability zone for all resources."
  type        = string
  default     = "ru-central1-a"
}

variable "cluster_name" {
  description = "Prefix for VM and resource names."
  type        = string
  default     = "k3s"
}

variable "agent_count" {
  description = "Number of k3s agent (worker) VMs."
  type        = number
  default     = 2

  validation {
    condition     = var.agent_count >= 1
    error_message = "agent_count must be at least 1."
  }
}

variable "network_name" {
  description = "VPC network name."
  type        = string
  default     = "k3s-net"
}

variable "subnet_name" {
  description = "VPC subnet name."
  type        = string
  default     = "k3s-subnet"
}

variable "subnet_cidr" {
  description = "IPv4 CIDR for the VPC subnet. Must not overlap with k3s pod/service CIDRs."
  type        = string
  default     = "10.0.0.0/24"
}

variable "ssh_user" {
  description = "Linux user created on the VMs via the ssh-keys metadata."
  type        = string
  default     = "deploy"
}

variable "ssh_public_key_path" {
  description = "Path to the SSH public key installed on the VMs."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "ssh_private_key_path" {
  description = "Path to the SSH private key written to the generated Ansible inventory."
  type        = string
  default     = "~/.ssh/id_ed25519"
}

variable "image_family" {
  description = "Yandex Cloud image family for the VM boot disk."
  type        = string
  default     = "ubuntu-2404-lts"
}

variable "platform_id" {
  description = "Yandex Cloud compute platform ID."
  type        = string
  default     = "standard-v3"
}

variable "vm_cores" {
  description = "Number of vCPUs per VM."
  type        = number
  default     = 2
}

variable "vm_memory" {
  description = "RAM per VM in GB."
  type        = number
  default     = 4
}

variable "vm_core_fraction" {
  description = "Guaranteed vCPU share in percent."
  type        = number
  default     = 100
}

variable "disk_size_gb" {
  description = "Boot disk size in GB."
  type        = number
  default     = 50
}

variable "disk_type" {
  description = "Boot disk type: network-ssd or network-hdd."
  type        = string
  default     = "network-hdd"

  validation {
    condition     = contains(["network-ssd", "network-hdd"], var.disk_type)
    error_message = "disk_type must be network-ssd or network-hdd."
  }
}

variable "server_preemptible" {
  description = "Make the control-plane VM preemptible. Not recommended for stable clusters."
  type        = bool
  default     = true
}

variable "agent_preemptible" {
  description = "Make agent VMs preemptible."
  type        = bool
  default     = true
}

variable "use_static_public_ips" {
  description = "Reserve static public IP addresses so the generated inventory stays valid even after VM restarts."
  type        = bool
  default     = true
}

variable "argocd_admin_password" {
  description = "ArgoCD admin password written to the generated inventory. Keep empty unless ArgoCD is deployed."
  type        = string
  default     = ""
  sensitive   = true
}

variable "allowed_ssh_cidrs" {
  description = "CIDRs allowed to connect over SSH."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "allowed_api_cidrs" {
  description = "CIDRs allowed to reach the k3s API on port 6443."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "allowed_nodeport_cidrs" {
  description = "CIDRs allowed to reach ingress NodePorts 30080 and 30443."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "argocd_repo_url" {
  type    = string
  default = "https://gitflic.ru/project/kmor76/k8s-setup.git"
}
variable "argocd_repo_username" {
  type      = string
  sensitive = true
}
variable "argocd_repo_password" {
  type      = string
  sensitive = true
}
