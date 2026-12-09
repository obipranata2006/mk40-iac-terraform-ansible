variable "docker_host" {
  type    = string
  default = "unix:///var/run/docker.sock"
}

variable "student_identifier" {
  description = "NIM atau kode kelompok (huruf kecil/angka)"
  type        = string
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/mk40_iac_key.pub"
}
