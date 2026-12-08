# Salidas de red para nodo1 y nodo2

output "nodo1_public_ip" {
  description = "IP pública de nodo1 (primario)"
  value       = oci_core_instance.nodo1.public_ip
}

output "nodo1_private_ip" {
  description = "IP privada de nodo1 (primario)"
  value       = oci_core_instance.nodo1.private_ip
}

output "nodo2_public_ip" {
  description = "IP pública de nodo2 (standby)"
  value       = oci_core_instance.nodo2.public_ip
}

output "nodo2_private_ip" {
  description = "IP privada de nodo2 (standby)"
  value       = oci_core_instance.nodo2.private_ip
}

output "ol8_image_used" {
  description = "OCID y nombre de la imagen Oracle Linux 8 seleccionada"
  value       = "${data.oci_core_images.ol8.images[0].display_name} (${data.oci_core_images.ol8.images[0].id})"
}
