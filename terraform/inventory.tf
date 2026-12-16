resource "local_file" "inventory" {
  filename = "${path.module}/../inventory/generated.yml"
  content  = yamlencode(local.inventory)
  # Applied by os.WriteFile only when the file is created and before umask,
  # so the real mode is set by the explicit chmod in the resource below.
  file_permission = "0666"
}

# Terraform in Docker runs as root and local_file never chmods an existing
# file, so make the generated inventory editable on the host explicitly.
resource "terraform_data" "inventory_permissions" {
  triggers_replace = [local_file.inventory.id]

  provisioner "local-exec" {
    command = "chmod 0666 '${abspath(local_file.inventory.filename)}'"
  }
}
