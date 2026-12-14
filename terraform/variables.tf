variable "yc_token" {
  description = "Temporary IAM token for Yandex Cloud"
  type        = string
  sensitive   = true
}

variable "cloud_id" {
  description = "Yandex Cloud ID"
  type        = string
  default     = "b1gne1kaf2el8su0mk1e"
}

variable "folder_id" {
  description = "Yandex Cloud folder ID"
  type        = string
  default     = "b1gna8mmnkfk50ed4nis"
}

variable "default_zone" {
  description = "Default Yandex Cloud availability zone"
  type        = string
  default     = "ru-central1-a"
}

variable "admin_cidr" {
  description = "Administrator public IP allowed to connect to bastion via SSH"
  type        = string
}
variable "ssh_public_key" {
  description = "Public SSH key for VM access"
  type        = string
  sensitive   = true
}