resource "docker_network" "lab" {
  name = "net-mk40-${var.student_identifier}"
}

resource "docker_image" "ubuntu_systemd" {
  name         = "mk40-ubuntu-systemd:24.04"
  keep_locally = true

  build {
    context = "${path.module}/../image"
    tag     = ["mk40-ubuntu-systemd:24.04"]
  }

  triggers = {
    dockerfile_hash = filesha1("${path.module}/../image/Dockerfile")
  }
}

resource "docker_container" "server" {
  name       = "mk40-${var.student_identifier}"
  hostname   = "mk40-${var.student_identifier}"
  image      = docker_image.ubuntu_systemd.image_id
  privileged = true
  must_run   = true

  tmpfs = {
    "/run"      = ""
    "/run/lock" = ""
    "/tmp"      = ""
  }

  ports {
    internal = 22
    external = 2222
    ip       = "127.0.0.1"
  }
  ports {
    internal = 8080
    external = 8090
    ip       = "127.0.0.1"
  }

  networks_advanced {
    name = docker_network.lab.name
  }

  upload {
    file    = "/root/.ssh/authorized_keys"
    content = file(pathexpand(var.ssh_public_key_path))
  }
}
