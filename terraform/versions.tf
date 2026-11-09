terraform {
  required_version = ">= 1.6"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "~> 0.244"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}
