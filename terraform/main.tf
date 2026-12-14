resource "yandex_vpc_network" "diplom_network" {
  name        = "diplom-network"
  description = "VPC network for Netology diploma"
  folder_id   = var.folder_id
}

resource "yandex_vpc_gateway" "nat_gateway" {
  name      = "diplom-nat-gateway"
  folder_id = var.folder_id

  shared_egress_gateway {}
}

resource "yandex_vpc_route_table" "private_route_table" {
  name       = "diplom-private-route-table"
  folder_id  = var.folder_id
  network_id = yandex_vpc_network.diplom_network.id

  static_route {
    destination_prefix = "0.0.0.0/0"
    gateway_id         = yandex_vpc_gateway.nat_gateway.id
  }
}

resource "yandex_vpc_subnet" "public_a" {
  name           = "public-a"
  description    = "Public subnet in ru-central1-a"
  folder_id      = var.folder_id
  zone           = "ru-central1-a"
  network_id     = yandex_vpc_network.diplom_network.id
  v4_cidr_blocks = ["10.10.10.0/24"]
}

resource "yandex_vpc_subnet" "public_b" {
  name           = "public-b"
  description    = "Public subnet in ru-central1-b"
  folder_id      = var.folder_id
  zone           = "ru-central1-b"
  network_id     = yandex_vpc_network.diplom_network.id
  v4_cidr_blocks = ["10.10.20.0/24"]
}

resource "yandex_vpc_subnet" "private_a" {
  name           = "private-a"
  description    = "Private subnet in ru-central1-a"
  folder_id      = var.folder_id
  zone           = "ru-central1-a"
  network_id     = yandex_vpc_network.diplom_network.id
  v4_cidr_blocks = ["10.10.30.0/24"]
  route_table_id = yandex_vpc_route_table.private_route_table.id
}

resource "yandex_vpc_subnet" "private_b" {
  name           = "private-b"
  description    = "Private subnet in ru-central1-b"
  folder_id      = var.folder_id
  zone           = "ru-central1-b"
  network_id     = yandex_vpc_network.diplom_network.id
  v4_cidr_blocks = ["10.10.40.0/24"]
  route_table_id = yandex_vpc_route_table.private_route_table.id
}
resource "yandex_vpc_subnet" "public_d" {
  name           = "public-d"
  description    = "Public subnet in ru-central1-d"
  folder_id      = var.folder_id
  zone           = "ru-central1-d"
  network_id     = yandex_vpc_network.diplom_network.id
  v4_cidr_blocks = ["10.10.50.0/24"]
}
resource "yandex_vpc_subnet" "private_e" {
  name           = "private-e"
  description    = "Private subnet in ru-central1-e"
  folder_id      = var.folder_id
  zone           = "ru-central1-e"
  network_id     = yandex_vpc_network.diplom_network.id
  v4_cidr_blocks = ["10.10.60.0/24"]
  route_table_id = yandex_vpc_route_table.private_route_table.id
}