# Estado del proyecto - Práctica Oracle 19c EE + Data Guard (Equipo H)

## Última actualización
2026-12-08 (UTC)

## Resumen de avance
- [x] Lectura completa de `spec_oracle_dataguard_equipo_H.md`
- [x] Actualización del spec por cambio a instalación mediante RPM (`oracle-database-ee-19c-1.0-1.x86_64.rpm`) sin ejecutar `configure`
- [x] Verificación de herramientas locales (`ssh -V`, `oci os ns get`, región/tenancy, hash SHA256 del RPM)
- [x] Creación de estructura de carpetas (`infra/`, `scripts/`, `sql/`, `docs/`, `evidencias/`, `.gitignore`)
- [x] Fase A: Infraestructura en OCI (Resource Manager / Terraform) — `nodo1` y `nodo2` activos y verificados
- [x] Fase B: Instalación Oracle 19c EE (RPM en ambos nodos, DBCA solo en `nodo1`) — `Oracle 19.3.0.0.0`, `ORCLCDB` y `PRACTICAPDB` en `READ WRITE`, listeners OK en ambos nodos (`evidencias/faseB.log`)
- [ ] Fase C: Datos de práctica (`05_datos.sql`)
- [ ] Fase D: Fase 1 - Data Guard (ASYNC)
- [ ] Fase E: Fase 2 - Backup en caliente RMAN y PITR
- [ ] Fase F: Fase 3 - Migración simulada (Switchover)
- [ ] Fase G: Documentación final (Slide, DRP, Migración, RACI, PDF único, `README_ambiente.md`)

## Cambio al Spec registrado
- Software Oracle 19c EE: se utilizará `oracle-database-ee-19c-1.0-1.x86_64.rpm` (SHA256 verificado: `c519397aea7af9f097cbde6597783f17964e5d53ea3fd90da042d4b65d379652`) en lugar de `LINUX.X64_193000_db_home.zip`.
- Instalación en ambos nodos con `oracle-database-preinstall-19c` + `dnf localinstall` sin ejecutar el script `configure` del RPM.
- `ORACLE_BASE=/opt/oracle` y `ORACLE_HOME=/opt/oracle/product/19c/dbhome_1` (se verificará la ruta exacta tras `dnf localinstall`).
- Creación de base de datos únicamente en `nodo1` con `dbca -silent` (CDB `ORCLCDB`, PDB `PRACTICAPDB`, datos en `/u02/oradata`, FRA en `/u02/fra`).

## Infraestructura desplegada (Fase A)
- **Stack Resource Manager:** `dg-lab-equipo-h`
  - **ID del stack:** `ocid1.ormstack.oc1.phx.amaaaaaaicefyfaazxotyigflfhk4blprg6ichvmbudd7wnqlcodwysroeba`
  - **Región:** `us-phoenix-1` (Availability Domain `rWyR:PHX-AD-1`)
  - **`allowed_cidr` configurado:** `177.230.135.94/32`
- **Recursos de red (7 recursos aplicados sin errores en 3m57s):**
  - VCN: `VCN-PracticaBD` (`10.0.0.0/24`)
  - Internet Gateway: `IGW-PracticaBD`
  - Route Table: `RT-PracticaBD`
  - Security List: `SL-PracticaBD` (SSH 22 y puertos 3000/9090 desde `allowed_cidr`; TCP completo e ICMP dentro de `10.0.0.0/24`)
  - Subred pública: `Subred-PracticaBD` (`10.0.0.0/24`)
- **Instancias Compute:**
  - `nodo1` (primario): IP pública `129.146.108.125`, IP privada `10.0.0.10`, VNIC `vnic-nodo1`, `VM.Standard.E5.Flex` (1 OCPU, 12 GB RAM, boot volume 150 GB, `139G` en `/`, imagen `Oracle-Linux-8.10-2026.11.20-0`)
  - `nodo2` (standby): IP pública `129.146.106.153`, IP privada `10.0.0.11`, VNIC `vnic-nodo2`, `VM.Standard.E5.Flex` (1 OCPU, 12 GB RAM, boot volume 150 GB, `139G` en `/`, imagen `Oracle-Linux-8.10-2026.11.20-0`)
- **Verificación de Fase A:** SSH con `opc` OK en ambos nodos; `/etc/hosts` (`nodo1`/`nodo2`), `/u01` y `/u02` (`/u02/oradata`, `/u02/fra`, `/u02/backup`, `/u02/aux`) OK; `firewalld` con puertos `1521/tcp 3000/tcp 9090/tcp 9100/tcp 9161/tcp` OK; `ping` bidireccional entre `10.0.0.10` y `10.0.0.11` con 0% pérdida (~0.3 ms).

## Valores medidos (se completarán conforme avancen las fases)
| Métrica | Valor | Origen / Evidencia |
|---|---|---|
| Región OCI | `us-phoenix-1` | `~/.oci/config` |
| Namespace Object Storage | `axqucs7lpf7v` | `evidencias/fase0.log` (`oci os ns get`) |
| IP pública / privada `nodo1` | `129.146.108.125` / `10.0.0.10` | Fase A (`evidencias/fase0.log`) |
| IP pública / privada `nodo2` | `129.146.106.153` / `10.0.0.11` | Fase A (`evidencias/fase0.log`) |
| Shape utilizado | `VM.Standard.E5.Flex` (1 OCPU, 12 GB RAM, 150 GB boot, OL 8.10) | Fase A (`evidencias/fase0.log`) |
| `ORACLE_HOME` real (RPM) | `/opt/oracle/product/19c/dbhome_1` | Fase B (`02_instalar_software.sh`, Oracle 19.3.0.0.0) |
| Transport lag / Apply lag | `[PENDIENTE]` | Fase D (`evidencias/fase1.log`) |
| Prueba de marca (latencia) | `[PENDIENTE]` | Fase D (`evidencias/fase1.log`) |
| Tamaño backup en caliente | `[PENDIENTE]` | Fase E (`evidencias/fase2.log`) |
| Duración `RECOVER TABLE` (PITR) | `[PENDIENTE]` | Fase E (`evidencias/fase2.log`) |
| Precisión PITR (hora objetivo vs real) | `[PENDIENTE]` | Fase E (`evidencias/fase2.log`) |
| Ventana sin escrituras (Switchover) | `[PENDIENTE]` | Fase F (`evidencias/fase3.log`) |
| Conteo y checksum antes/después | `[PENDIENTE]` | Fase F (`evidencias/fase3.log`) |

## Problemas y soluciones
- **Error de región en Terraform (`Plan` v1):** el proveedor `oci` falló con `can not get region from Terraform configuration (InstancePrincipal)` porque faltaba especificar la región. **Solución:** se agregó `variable "region"` (por defecto `us-phoenix-1`) en `infra/variables.tf` y `region = var.region` en `provider "oci"` de `infra/main.tf`, sin credenciales embebidas.
- **Bloqueo de `cloud-init` en `firewall-cmd`:** durante el primer arranque, `firewall-cmd --permanent --add-port=...` quedó bloqueado esperando respuesta D-Bus de `firewalld` (`DBusException: org.freedesktop.DBus.Error.NoReply`), manteniendo `cloud-init status` en `running`. **Solución:** se terminaron los procesos `firewall-cmd` atascados por SSH, se reinició `firewalld` y se aplicaron los puertos `1521, 3000, 9090, 9100, 9161/tcp` en ambos nodos (`cloud-init status` -> `done`). Además, se actualizó `infra/cloud-init.yaml` (y `infra/oci-dg-lab.zip`) para usar `firewall-offline-cmd` antes de iniciar `firewalld` en futuros despliegues.
- **Auditoría de scripts de Fase B (antes de ejecutar):** `01_preparar_so.sh` hacía `chown -R`/`chmod -R` sobre `/opt/oracle` (riesgo en re-ejecución tras instalar el RPM) y dejaba SELinux en `Enforcing`; `02_instalar_software.sh` recibía la PAR por argumento CLI (visible en `ps`) y `curl` sin `-sS --retry`; `03_crear_base.sh` pasaba `ORACLE_PWD` por línea de comandos y no fijaba `-memoryMgmtType AUTO_SGA` para evitar conflicto AMM/`/dev/shm` en 12 GB RAM; `04_verificar.sh` no validaba usuario `oracle` ni `memory_target`; `env.sh` duplicaba `$ORACLE_HOME/bin` en `PATH` al re-cargar. **Solución:** todos los scripts de `scripts/` fueron corregidos localmente (conservando LF) y se configuró SELinux en `permissive` (`setenforce 0` + `/etc/selinux/config`) antes de copiarlos y ejecutarlos.

- **Error de `pgrep -x` en `03_crear_base.sh` y `04_verificar.sh`:** `pgrep -x "ora_pmon_ORCLCDB"` falló porque Linux trunca `/proc/<pid>/comm` a 15 caracteres (`ora_pmon_ORCLCD`). **Solución:** se reemplazó por `pgrep -f "^ora_pmon_${ORACLE_SID}([[:space:]]|$)"` en ambos scripts y se re-desplegaron.

## Próximo paso (Fase C)
- **Fase B completada:** `oracle-database-preinstall-19c` y `oracle-database-ee-19c` instalados en ambos nodos; PAR temporal y objeto RPM eliminados del bucket `dg-lab-rpm-equipo-h` (bucket conservado); `ORCLCDB` y `PRACTICAPDB` creadas y en `READ WRITE` en `nodo1` (`AUTO_SGA`: `sga_target=4G`, `pga_aggregate_target=1G`, FRA `/u02/fra` `20G`); `lsnrctl status` OK en ambos nodos (`evidencias/faseB.log`).
- **Siguiente:** Fase C — crear `sql/05_datos.sql` y ejecutarlo en `PRACTICAPDB` de `nodo1` (tablespaces `TBS_P2_DATOS`/`TBS_P2_INDICES`, usuario `DBA_USER`, tablas `P2_CLIENTES`, `P2_VENTAS`, `P3_PITR_DEMO`, `P3_CARGA`).
