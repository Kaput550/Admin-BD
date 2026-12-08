# Variables de infraestructura para el ambiente Oracle 19c EE + Data Guard (Equipo H)

variable "region" {
  type        = string
  default     = "us-phoenix-1"
  description = "Región de OCI donde se desplegarán los recursos."
}

variable "compartment_ocid" {
  type        = string
  description = "OCID del compartimento donde se desplegarán los recursos (compartimento raíz de la tenancy)."
}

variable "ssh_public_key" {
  type        = string
  description = "Contenido de la llave pública SSH para acceder como usuario opc a nodo1 y nodo2."
}

variable "allowed_cidr" {
  type        = string
  default     = "0.0.0.0/0"
  description = "CIDR permitido para SSH (22) y monitoreo (3000, 9090). Nota: restringir a la IP pública del equipo si se desea mayor seguridad."
}

variable "availability_domain_index" {
  type        = number
  default     = 0
  description = "Índice del Availability Domain (0 por defecto)."
}

variable "instance_shape" {
  type        = string
  default     = "VM.Standard.E5.Flex"
  description = "Shape de las VMs. Si no hay capacidad en la región, usar VM.Standard.E4.Flex."
}

variable "ocpus" {
  type        = number
  default     = 1
  description = "Número de OCPUs por VM."
}

variable "memory_in_gbs" {
  type        = number
  default     = 12
  description = "Memoria RAM en GB por VM."
}

variable "boot_volume_size_in_gbs" {
  type        = number
  default     = 150
  description = "Tamaño del boot volume en GB por VM."
}

variable "nodo1_private_ip" {
  type        = string
  default     = "10.0.0.10"
  description = "IP privada fija para nodo1 (primario)."
}

variable "nodo2_private_ip" {
  type        = string
  default     = "10.0.0.11"
  description = "IP privada fija para nodo2 (standby)."
}
