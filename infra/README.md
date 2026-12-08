# Despliegue de Infraestructura (OCI Resource Manager)

1. Ir en la consola de OCI a **Developer Services -> Resource Manager -> Stacks**.
2. Hacer clic en **Create stack** y seleccionar **My configuration -> .Zip file**.
3. Subir el archivo `oci-dg-lab.zip` (contiene `main.tf`, `variables.tf`, `outputs.tf` y `cloud-init.yaml`).
4. Asignar nombre al stack (ej. `dg-lab-equipo-h`) y elegir el compartimento raíz.
5. Completar las variables: `compartment_ocid`, `ssh_public_key`, y opcionalmente restringir `allowed_cidr` a la IP del equipo (por defecto `0.0.0.0/0`).
6. Revisar y crear el stack.
7. Ejecutar **Plan** y validar que se creen VCN, IGW, Route Table, Security List, Subred y 2 instancias (`nodo1`, `nodo2`).
8. Ejecutar **Apply** y esperar la finalización (< 5 minutos).
9. Consultar en **Outputs** las IPs públicas y privadas de `nodo1` y `nodo2`.
10. Verificar acceso `ssh opc@<ip_publica>` y `ping` entre IPs privadas (`10.0.0.10` y `10.0.0.11`).
