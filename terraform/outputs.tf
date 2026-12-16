output "network_id" {
  description = "Diploma VPC network ID"
  value       = yandex_vpc_network.diplom_network.id
}

output "public_subnet_a_id" {
  description = "Public subnet ID in ru-central1-a"
  value       = yandex_vpc_subnet.public_a.id
}

output "public_subnet_b_id" {
  description = "Public subnet ID in ru-central1-b"
  value       = yandex_vpc_subnet.public_b.id
}

output "public_subnet_d_id" {
  description = "Public subnet ID in ru-central1-d"
  value       = yandex_vpc_subnet.public_d.id
}

output "private_subnet_a_id" {
  description = "Private subnet ID in ru-central1-a"
  value       = yandex_vpc_subnet.private_a.id
}

output "private_subnet_b_id" {
  description = "Private subnet ID in ru-central1-b"
  value       = yandex_vpc_subnet.private_b.id
}

output "nat_gateway_id" {
  description = "NAT Gateway ID"
  value       = yandex_vpc_gateway.nat_gateway.id
}

output "bastion_public_ip" {
  description = "Public IP address of bastion host"
  value       = yandex_compute_instance.bastion.network_interface[0].nat_ip_address
}

output "zabbix_public_ip" {
  description = "Public IP address of Zabbix server"
  value       = yandex_compute_instance.zabbix.network_interface[0].nat_ip_address
}

output "kibana_public_ip" {
  description = "Public IP address of Kibana server"
  value       = yandex_compute_instance.kibana.network_interface[0].nat_ip_address
}

output "vm_fqdns" {
  description = "Internal FQDN names of all virtual machines"

  value = {
    bastion       = yandex_compute_instance.bastion.fqdn
    web_1         = yandex_compute_instance.web_1.fqdn
    web_2         = yandex_compute_instance.web_2.fqdn
    zabbix        = yandex_compute_instance.zabbix.fqdn
    elasticsearch = yandex_compute_instance.elasticsearch.fqdn
    kibana        = yandex_compute_instance.kibana.fqdn
  }
}
output "private_subnet_e_id" {
  description = "Private subnet ID in ru-central1-e"
  value       = yandex_vpc_subnet.private_e.id
}
output "alb_public_ip" {
  description = "Public IP address of the Application Load Balancer"
  value       = yandex_alb_load_balancer.web_alb.listener[0].endpoint[0].address[0].external_ipv4_address[0].address
}