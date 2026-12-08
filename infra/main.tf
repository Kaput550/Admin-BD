# Infraestructura mínima OCI para práctica Oracle 19c EE + Data Guard (Equipo H)
# Sin credenciales embebidas: OCI Resource Manager inyecta la autenticación del proveedor.

terraform {
  required_version = ">= 1.2.0"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 5.0.0"
    }
  }
}

provider "oci" {
  region = var.region
}

data "oci_identity_availability_domains" "ads" {
  compartment_id = var.compartment_ocid
}

data "oci_core_images" "ol8" {
  compartment_id           = var.compartment_ocid
  operating_system         = "Oracle Linux"
  operating_system_version = "8"
  shape                    = var.instance_shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"

  filter {
    name   = "display_name"
    values = ["^Oracle-Linux-8\\.[0-9]+-[0-9]{4}\\.[0-9]{2}\\.[0-9]{2}-[0-9]+$"]
    regex  = true
  }
}

resource "oci_core_vcn" "vcn_practica" {
  compartment_id = var.compartment_ocid
  cidr_blocks    = ["10.0.0.0/24"]
  display_name   = "VCN-PracticaBD"
  dns_label      = "vcnpracticabd"
}

resource "oci_core_internet_gateway" "igw_practica" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.vcn_practica.id
  display_name   = "IGW-PracticaBD"
  enabled        = true
}

resource "oci_core_route_table" "rt_practica" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.vcn_practica.id
  display_name   = "RT-PracticaBD"

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.igw_practica.id
  }
}

resource "oci_core_security_list" "sl_practica" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.vcn_practica.id
  display_name   = "SL-PracticaBD"

  # Egress total
  egress_security_rules {
    protocol    = "all"
    destination = "0.0.0.0/0"
  }

  # Ingress SSH (puerto 22) desde allowed_cidr
  ingress_security_rules {
    protocol = "6" # TCP
    source   = var.allowed_cidr
    tcp_options {
      min = 22
      max = 22
    }
  }

  # Ingress TCP todos los puertos dentro de la subred 10.0.0.0/24 (Data Guard, listener, exporters 9100/9161)
  ingress_security_rules {
    protocol = "6" # TCP
    source   = "10.0.0.0/24"
  }

  # Ingress ICMP dentro de la subred 10.0.0.0/24 (verificación con ping entre nodos)
  ingress_security_rules {
    protocol = "1" # ICMP
    source   = "10.0.0.0/24"
  }

  # Ingress TCP 3000 (Grafana del compañero) desde allowed_cidr
  ingress_security_rules {
    protocol = "6"
    source   = var.allowed_cidr
    tcp_options {
      min = 3000
      max = 3000
    }
  }

  # Ingress TCP 9090 (Prometheus del compañero) desde allowed_cidr
  ingress_security_rules {
    protocol = "6"
    source   = var.allowed_cidr
    tcp_options {
      min = 9090
      max = 9090
    }
  }
}

resource "oci_core_subnet" "subred_practica" {
  compartment_id             = var.compartment_ocid
  vcn_id                     = oci_core_vcn.vcn_practica.id
  cidr_block                 = "10.0.0.0/24"
  display_name               = "Subred-PracticaBD"
  dns_label                  = "subredbd"
  prohibit_public_ip_on_vnic = false
  route_table_id             = oci_core_route_table.rt_practica.id
  security_list_ids          = [oci_core_security_list.sl_practica.id]
}

locals {
  ad_name  = data.oci_identity_availability_domains.ads.availability_domains[var.availability_domain_index].name
  image_id = data.oci_core_images.ol8.images[0].id
}

resource "oci_core_instance" "nodo1" {
  availability_domain = local.ad_name
  compartment_id      = var.compartment_ocid
  display_name        = "nodo1"
  shape               = var.instance_shape

  shape_config {
    ocpus         = var.ocpus
    memory_in_gbs = var.memory_in_gbs
  }

  create_vnic_details {
    subnet_id        = oci_core_subnet.subred_practica.id
    display_name     = "vnic-nodo1"
    hostname_label   = "nodo1"
    assign_public_ip = true
    private_ip       = var.nodo1_private_ip
  }

  source_details {
    source_type             = "image"
    source_id               = local.image_id
    boot_volume_size_in_gbs = var.boot_volume_size_in_gbs
  }

  metadata = {
    ssh_authorized_keys = var.ssh_public_key
    user_data = base64encode(templatefile("${path.module}/cloud-init.yaml", {
      hostname = "nodo1"
      nodo1_ip = var.nodo1_private_ip
      nodo2_ip = var.nodo2_private_ip
    }))
  }
}

resource "oci_core_instance" "nodo2" {
  availability_domain = local.ad_name
  compartment_id      = var.compartment_ocid
  display_name        = "nodo2"
  shape               = var.instance_shape

  shape_config {
    ocpus         = var.ocpus
    memory_in_gbs = var.memory_in_gbs
  }

  create_vnic_details {
    subnet_id        = oci_core_subnet.subred_practica.id
    display_name     = "vnic-nodo2"
    hostname_label   = "nodo2"
    assign_public_ip = true
    private_ip       = var.nodo2_private_ip
  }

  source_details {
    source_type             = "image"
    source_id               = local.image_id
    boot_volume_size_in_gbs = var.boot_volume_size_in_gbs
  }

  metadata = {
    ssh_authorized_keys = var.ssh_public_key
    user_data = base64encode(templatefile("${path.module}/cloud-init.yaml", {
      hostname = "nodo2"
      nodo1_ip = var.nodo1_private_ip
      nodo2_ip = var.nodo2_private_ip
    }))
  }
}
