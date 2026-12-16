resource "local_file" "inventory" {
  filename = "${path.module}/../inventory/generated.yml"
  content  = yamlencode(local.inventory)
  # Terraform runs as root inside Docker, so 0666 keeps the file editable on
  # the host; local_file can only set the mode, not the owner.
  file_permission = "0666"
}
