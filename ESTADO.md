# Estado del proyecto - Práctica Oracle 19c EE + Data Guard (Equipo H)

## Última actualización
2026-12-08 (UTC)

## PUNTO DE REANUDACIÓN
- **Fases A, B, C: completadas y verificadas**
  - **Fase A:** VCN `VCN-PracticaBD`, subred pública `10.0.0.0/24`, `nodo1` (`129.146.108.125` / `10.0.0.10`) y `nodo2` (`129.146.106.153` / `10.0.0.11`) activos con OL 8.10 (`VM.Standard.E5.Flex`, 1 OCPU, 12 GB RAM, 150 GB boot).
  - **Fase B:** Oracle 19c EE (`19.3.0.0.0`) instalado vía RPM sin `configure` en ambos nodos (`ORACLE_HOME=/opt/oracle/product/19c/dbhome_1`); `ORCLCDB` y `PRACTICAPDB` en `READ WRITE` en `nodo1` (`AUTO_SGA`: `sga_target=4G`, `pga_aggregate_target=1G`, FRA `/u02/fra`); listeners OK en ambos nodos (`evidencias/faseB.log`).
  - **Fase C:** `sql/05_datos.sql` ejecutado en `PRACTICAPDB` (`nodo1`): `TBS_P2_DATOS` y `TBS_P2_INDICES` en `/u02/oradata/ORCLCDB/PRACTICAPDB/`, `DBA_USER`, `P2_CLIENTES` (40,000), `P2_VENTAS` (12,000), `P3_PITR_DEMO` (10), `P3_CARGA` (0), `P2_IDX_CLIENTES_NOMBRE` en `TBS_P2_INDICES` (`evidencias/faseC.log`).
- **Fase D (Fase 1 del spec — Data Guard ASYNC):**
  - **Tramo (a) completado:** `nodo1` (`ORCLCDB`) en `ARCHIVELOG`, `FORCE LOGGING`, `FLASHBACK ON`, `db_recovery_file_dest_size=30G`, 4 Standby Redo Logs de `209,715,200` bytes (mismo tamaño que los 3 Online Redo Logs), `ORCLCDB_DGMGRL` en `listener.ora` y registro dinámico activo (`ORCLCDB` y `practicapdb` `READY`).
  - **Tramo (b) en cierre:** `RMAN DUPLICATE FROM ACTIVE DATABASE` terminado en **149 s** (`2026-12-08T11:09:17Z`–`11:11:46Z`; `4.1G` en `/u02/oradata/ORCLCDB`, `1.4G` en `/u02/fra`); `ORCLCDB_STBY` abierto en `READ ONLY WITH APPLY`, `PRACTICAPDB` en `READ ONLY`, `FLASHBACK ON`, `MRP0` activo (`WAIT_FOR_LOG`, `SEQUENCE# 11`).
- **PENDIENTE EXACTO:**
  1. En `nodo1`, `V$ARCHIVE_DEST_STATUS` muestra `ORA-16058` cacheado en `LOG_ARCHIVE_DEST_2` (del estado `NOMOUNT` previo). Ejecutar en `nodo1`: `ALTER SYSTEM SET LOG_ARCHIVE_DEST_STATE_2=DEFER SCOPE=MEMORY;`, `ALTER SYSTEM SET LOG_ARCHIVE_DEST_STATE_2=ENABLE SCOPE=MEMORY;`, `ALTER SYSTEM SWITCH LOGFILE;` y verificar `STATUS=VALID` (sin errores) en `nodo1` y `V$DATAGUARD_STATS` (`transport lag`/`apply lag`) + `MRP0` en `nodo2`.
  2. **Tramo (c):** ejecutar `scripts/12_dg_broker.sh` en `nodo1` (`dg_broker_start=TRUE` en ambos, `CREATE CONFIGURATION`, `ADD DATABASE ORCLCDB_STBY`, `LogXptMode=ASYNC`, `ENABLE CONFIGURATION`) y tomar las **capturas guiadas de Fase 1** con `scripts/check_dg.sh` (`broker`, `dest`, `lag`, `marca` en `P3_CARGA` visible en `nodo2`), guardándolas en `evidencias/fase1.log`.
- **Capturas realizadas vs. pendientes:**
  - **Tomadas (3):** Captura 1 (`04_verificar.sh` en `nodo1`), Captura 2 (`04_verificar.sh` en `nodo2`), Captura 3 (`06_verificar_datos.sh` en `nodo1`).
  - **Pendientes:** Capturas de Fase 1 (`SHOW CONFIGURATION` / `SHOW DATABASE ORCLCDB_STBY`, `V$ARCHIVE_DEST_STATUS` en primario, `V$DATAGUARD_STATS` en standby, fila de prueba en `P3_CARGA` en `nodo2`), más capturas de Fases E, F y G.
- **Fases pendientes (orden del spec):**
  - **Fase E (Fase 2):** `20_carga_concurrente.sh`, `21_backup.sh` (RMAN online + `VALIDATE`), `22_pitr_tabla.sh` (`RECOVER TABLE` de `P3_PITR_DEMO`), `23_restauracion_completa.sh` (opcional).
  - **Fase F (Fase 3):** `30_escritor.sh`, `31_switchover.sh`, `32_verificar.sh` (y switchover de regreso a `nodo1`).
  - **Fase G:** Diapositiva resumen, DRP, procedimiento de migración, matriz RACI, PDF único y `README_ambiente.md`.
- **Estado de recursos:**
  - `nodo1`: IP pública `129.146.108.125`, IP privada `10.0.0.10` (**encendida** al guardar este punto).
  - `nodo2`: IP pública `129.146.106.153`, IP privada `10.0.0.11` (**encendida** al guardar este punto).
  - Stack Resource Manager: `dg-lab-equipo-h` (`us-phoenix-1`, `allowed_cidr` `177.230.135.94/32`).
  - Bucket Object Storage: `dg-lab-rpm-equipo-h` (sin objetos ni PARs; conservar hasta el final).
  - Variables y credenciales locales: `scripts/env.sh` (local, ignorado por git) y `/home/oracle/env.sh` en ambas VMs; `README_ambiente.md` pendiente de crear en Fase G (sin contraseñas en `ESTADO.md` ni en `evidencias/`).
- **Lecciones aprendidas:**
  - **Registro dinámico (`ORA-12514`):** `dbca` deja `local_listener=LISTENER_ORCLCDB`; al sobrescribir `tnsnames.ora`, se rompió la resolución y el listener dejó de registrar `ORCLCDB` y `practicapdb`. Solución: fijar `LOCAL_LISTENER='(ADDRESS=(PROTOCOL=TCP)(HOST=nodo1)(PORT=1521))'` e incluir `LISTENER_ORCLCDB` en `tnsnames.ora` (`10_dg_primario.sh`), y `local_listener` de `nodo2` en `11b_rman_duplicate.sh`.
  - **`firewalld` en `cloud-init`:** `firewall-cmd` se bloqueaba por D-Bus en el primer arranque; se corrigió usando `firewall-offline-cmd` en `infra/cloud-init.yaml`.
  - **SELinux:** configurado en `Permissive` (`setenforce 0` + `/etc/selinux/config`) en ambos nodos por `01_preparar_so.sh`.
  - **`pgrep -x`:** Linux trunca `comm` a 15 caracteres (`ora_pmon_ORCLCDB` tiene 16); usar `pgrep -f "^ora_pmon_${ORACLE_SID}([[:space:]]|$)"`.
- **Instrucciones para reanudar con otro agente:**
  1. Leer `spec_oracle_dataguard_equipo_H.md` y luego `ESTADO.md`.
  2. Verificar que `nodo1` y `nodo2` responden por SSH (`$HOME\.ssh\oci_lab`; si cambió tu IP pública, actualizar `allowed_cidr` del stack), que ambos listeners están arriba (`lsnrctl status`) y que `ORCLCDB_STBY` sigue aplicando redo (`MRP0`).
  3. Si las VMs fueron apagadas y se vuelven a encender, levantar en este orden (como `oracle`):
     - En `nodo1`: `lsnrctl start` -> `sqlplus / as sysdba` (`STARTUP`, verificar `ORCLCDB` y `PRACTICAPDB` en `READ WRITE`).
     - En `nodo2`: `lsnrctl start` -> `sqlplus / as sysdba` (`STARTUP MOUNT`, `ALTER DATABASE OPEN READ ONLY;`, `ALTER PLUGGABLE DATABASE ALL OPEN READ ONLY;`, `ALTER DATABASE RECOVER MANAGED STANDBY DATABASE USING CURRENT LOGFILE DISCONNECT FROM SESSION;`).
  4. Continuar exactamente desde el **PENDIENTE EXACTO** arriba indicado.

## Resumen de avance
- [x] Lectura completa de `spec_oracle_dataguard_equipo_H.md`
- [x] Actualización del spec por cambio a instalación mediante RPM (`oracle-database-ee-19c-1.0-1.x86_64.rpm`) sin ejecutar `configure`
- [x] Verificación de herramientas locales (`ssh -V`, `oci os ns get`, región/tenancy, hash SHA256 del RPM)
- [x] Creación de estructura de carpetas (`infra/`, `scripts/`, `sql/`, `docs/`, `evidencias/`, `.gitignore`)
- [x] Fase A: Infraestructura en OCI (Resource Manager / Terraform) — `nodo1` y `nodo2` activos y verificados
- [x] Fase B: Instalación Oracle 19c EE (RPM en ambos nodos, DBCA solo en `nodo1`) — `Oracle 19.3.0.0.0`, `ORCLCDB` y `PRACTICAPDB` en `READ WRITE`, listeners OK en ambos nodos (`evidencias/faseB.log`)
- [x] Fase C: Datos de práctica (`05_datos.sql`) — `TBS_P2_DATOS`/`TBS_P2_INDICES` en `/u02/oradata/ORCLCDB/PRACTICAPDB/`, `DBA_USER`, `P2_CLIENTES` (40,000), `P2_VENTAS` (12,000), `P3_PITR_DEMO` (10), `P3_CARGA` (0), `P2_IDX_CLIENTES_NOMBRE` en `TBS_P2_INDICES` (`evidencias/faseC.log`)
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

## Próximo paso (Fase D)
- **Fase C completada:** datos de práctica cargados y verificados en `PRACTICAPDB` (`nodo1`) con `log_mode=NOARCHIVELOG` sin modificar (`evidencias/faseC.log`).
- **Siguiente:** Fase D (Fase 1 del spec) — configurar Data Guard ASYNC entre `nodo1` (`ORCLCDB`) y `nodo2` (`ORCLCDB_STBY`) con `10_dg_primario.sh`, `11_dg_standby.sh`, `12_dg_broker.sh` y `check_dg.sh`.
