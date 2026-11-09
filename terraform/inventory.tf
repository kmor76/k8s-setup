resource "local_file" "inventory" {
  filename        = "${path.module}/../inventory/generated.yml"
  content         = yamlencode(local.inventory)
  file_permission = "0644"
}
