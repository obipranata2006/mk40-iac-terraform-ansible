output "ssh_connection_command" {
  value = "ssh -i ~/.ssh/mk40_iac_key -p 2222 -o UserKnownHostsFile=/dev/null root@127.0.0.1"
}

output "app_url" {
  value = "http://127.0.0.1:8090"
}

resource "local_file" "ansible_inventory" {
  filename = "${path.module}/../ansible/inventory.ini"
  content  = <<-EOT
    [target_servers]
    mk40-server ansible_host=127.0.0.1 ansible_port=2222 ansible_user=root ansible_ssh_private_key_file=~/.ssh/mk40_iac_key ansible_python_interpreter=/usr/bin/python3 ansible_ssh_common_args='-o UserKnownHostsFile=/dev/null'
  EOT
}
