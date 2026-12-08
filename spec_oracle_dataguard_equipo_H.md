# Spec: Ambiente Oracle 19c EE + Data Guard en OCI (Equipo H)

Documento para agentes de código. Cada agente (A–G) tiene entradas, salidas y criterio de aceptación. Un humano ejecuta los comandos por SSH y toma las capturas indicadas; los agentes generan scripts y documentos.

## 1. Objetivo

Levantar el **mínimo indispensable** en una cuenta nueva de Oracle Cloud para completar tres actividades de la materia de administración de bases de datos y producir sus entregables:

1. **Fase 1 – Réplica:** Data Guard (ASYNC) entre dos nodos.
2. **Fase 2 – Backup en caliente:** RMAN online + archive logs, restauración real y PITR.
3. **Fase 3 – Migración simulada:** Data Guard switchover.

Entregables que salen de este trabajo:

- Diapositiva resumen con las métricas de la sección 8.
- Plan de Recuperación ante Desastres (DRP) y procedimiento de migración documentado (secciones 4.1, 4.2 y 4.3 del enunciado).
- Un PDF único que reúna lo anterior.

Otro integrante hará después monitoreo y auditoría sobre **este mismo ambiente**. No hay que construir nada de eso, solo no bloquearlo (sección 7).

## 2. Reglas

- **No hacer nada que no alimente un entregable.** Si un paso no produce una métrica, una captura o un documento pedido, se omite.
- **Los documentos describen el ambiente tal como es:** Oracle Database 19c Enterprise Edition, base primaria y base standby con Data Guard. No afirmar ni sugerir RAC, ASM ni Grid Infrastructure en ningún texto, comando o captura. No usar nombres que los sugieran (nada de `RACDB`, `racpub`, etc.).
- Todo script debe ser **idempotente cuando sea razonable**, correr como el usuario indicado y escribir su salida a `/home/oracle/evidencias/<fase>.log` con marcas de tiempo (`ts()` o `date -u`).
- Ninguna contraseña real en los documentos finales. Usar variables (`$ORACLE_PWD`).
- Comentarios en los scripts en español.

## 3. Decisiones ya tomadas

| Tema | Decisión |
|---|---|
| Edición | Oracle Database **19c Enterprise Edition** (necesaria para Data Guard Broker) |
| Recurso OCI | VMs de Compute con Oracle Linux, instalación manual por script |
| Descartados | Autonomous, Base Database Service (DBCS), Docker / Free |
| Despliegue | Híbrido: **Resource Manager** (Terraform) solo para la infraestructura; scripts bash/SQL/RMAN para todo lo demás |
| Réplica | **ASYNC** (`LogXptMode=ASYNC`) |
| Región | Una sola (la predeterminada de la cuenta) |
| Nodo extra | **No se crea nodo3.** La migración es un switchover entre los dos nodos. Solo se agrega un nodo si el profesor exige nodos nuevos. |

## 4. Arquitectura

| Elemento | Valor |
|---|---|
| VCN / subred | `VCN-PracticaBD` / `Subred-PracticaBD`, `10.0.0.0/24`, subred **pública** (para SSH directo) |
| VMs | `nodo1` (primario), `nodo2` (standby) |
| Shape | `VM.Standard.E5.Flex`, 1 OCPU, 12 GB RAM (si no hay capacidad, `E4.Flex` con la misma configuración) |
| Imagen | Oracle Linux **8** (la 19c base no está certificada en OL9) |
| Disco | Boot volume de 150 GB por VM; sin block volume adicional |
| Directorios | `/opt/oracle` (software vía RPM), `/u02/oradata` (datos), `/u02/fra` (fast recovery area), `/u02/backup` |
| Base primaria | CDB `ORCLCDB`, `DB_UNIQUE_NAME=ORCLCDB`, SID `ORCLCDB`, PDB `PRACTICAPDB` |
| Base standby | `DB_UNIQUE_NAME=ORCLCDB_STBY`, SID `ORCLCDB`, misma estructura de directorios que el primario |
| Memoria Oracle | `SGA_TARGET` ≈ 4 GB, `PGA_AGGREGATE_TARGET` ≈ 1 GB en cada nodo |
| Listener | Puerto 1521, con entrada estática `ORCLCDB_DGMGRL` / `ORCLCDB_STBY_DGMGRL` para Broker |
| Usuarios SO | `oracle` (grupos `oinstall`, `dba`, `oper`, `backupdba`, `dgdba`, `kmdba`), `opc` (admin) |
| Nombres DNS | `nodo1`, `nodo2` resueltos por `/etc/hosts` en ambas VMs |

## 5. Convención de variables

Todos los scripts leen un archivo `env.sh` que el agente B genera y que se copia a ambas VMs:

```bash
export NODO1_IP=...        # IP privada de nodo1
export NODO2_IP=...        # IP privada de nodo2
export ORACLE_BASE=/opt/oracle
export ORACLE_HOME=/opt/oracle/product/19c/dbhome_1
export ORACLE_SID=ORCLCDB
export ORACLE_PWD='<definir>'   # contraseña SYS/SYSTEM/PDBADMIN
export PATH=$ORACLE_HOME/bin:$PATH
export EVID=/home/oracle/evidencias
```

## 6. Agentes y tareas

### Agente A – Infraestructura (Resource Manager)

**Entrega:** un `.zip` con archivos Terraform (`main.tf`, `variables.tf`, `outputs.tf`, `cloud-init.yaml`) más un README de 10 líneas con los pasos en la consola (Developer Services → Resource Manager → Create stack → subir .zip → Plan → Apply).

**Requisitos:**

- Proveedor `oci` sin credenciales en el código (Resource Manager inyecta la autenticación).
- Variables: `compartment_ocid`, `ssh_public_key`, `allowed_cidr` (por defecto `0.0.0.0/0`, con nota de restringirlo a la IP del equipo), `availability_domain_index` (por defecto 0).
- Recursos: VCN, internet gateway, route table, security list, subred pública, 2 instancias, con la imagen Oracle Linux 8 más reciente obtenida por `data "oci_core_images"`.
- Security list:
  - Ingress TCP 22 desde `allowed_cidr`.
  - Ingress TCP todos los puertos desde `10.0.0.0/24` (Data Guard, listener, y puertos 9100/9161 de exporters).
  - Ingress TCP 3000 y 9090 desde `allowed_cidr` (Grafana y Prometheus del compañero).
  - Egress todo.
- `cloud-init`: fija el hostname, agrega ambos nodos a `/etc/hosts` (las IP privadas se pasan por template), abre en `firewalld` los puertos 1521, 3000, 9090, 9100, 9161, y crea `/u01`, `/u02`.
- `outputs.tf`: IP pública y privada de cada nodo.

**Aceptación:** `terraform validate` pasa; el Apply crea todo en menos de 5 minutos; `ssh opc@<ip>` entra a ambos y `ping` entre IP privadas funciona.

### Agente B – Instalación de Oracle 19c EE

**Entrada:** `oracle-database-ee-19c-1.0-1.x86_64.rpm` subido a un bucket de Object Storage con una Pre-Authenticated Request (PAR); el agente sube el RPM y genera la PAR por OCI CLI.

**Entrega:** `env.sh` y scripts numerados, para ejecutarse en **ambos nodos** salvo que se indique:

1. `01_preparar_so.sh` (root): `dnf install -y oracle-database-preinstall-19c`, crear directorios (`/u02/oradata`, `/u02/fra`, `/u02/backup`, `/u02/aux`, `/home/oracle/evidencias`), ajustar propietarios (`chown` de `/u02` a `oracle:oinstall`), `/etc/hosts` si falta.
2. `02_instalar_software.sh` (root + oracle): descargar el RPM desde la PAR con `curl`, instalar con `dnf localinstall -y oracle-database-ee-19c-1.0-1.x86_64.rpm` (**NO ejecutar** el script `configure` del RPM, ya que crearía una base por defecto). Verificar la ruta real de `$ORACLE_HOME` (normalmente `/opt/oracle/product/19c/dbhome_1`) y actualizar `env.sh` con `ORACLE_BASE=/opt/oracle`.
3. `03_crear_base.sh` (oracle, **solo nodo1**): `netca -silent` y `dbca -silent -createDatabase` con CDB `ORCLCDB`, PDB `PRACTICAPDB`, almacenamiento en filesystem (`/u02/oradata`), FRA en `/u02/fra` (20 GB), `SGA_TARGET` y `PGA` según la sección 4, `characterset AL32UTF8`. Después: `ALTER PLUGGABLE DATABASE PRACTICAPDB SAVE STATE;`.
4. `04_verificar.sh`: imprime `v$version`, `v$database`, `v$pdbs` y estado del listener.

**Notas:**

- En ambos nodos se instala únicamente el software mediante `oracle-database-preinstall-19c` + `dnf localinstall` del RPM (sin correr `/etc/init.d/oracledb_ORCLCDB-19c configure`).
- El software se instala en ambos nodos; la base solo se crea en nodo1 con `dbca` silencioso.

**Aceptación:** `sqlplus / as sysdba` en nodo1 muestra `OPEN READ WRITE` para `ORCLCDB` y `PRACTICAPDB`; `lsnrctl status` OK en ambos nodos.

### Agente C – Datos de práctica

**Entrega:** `05_datos.sql` (ejecutable en `PRACTICAPDB` como `SYSDBA`) con:

- Tablespaces `TBS_P2_DATOS` y `TBS_P2_INDICES` (datafile 500 MB autoextend cada uno).
- Usuario `DBA_USER` con cuota en ambos tablespaces y privilegios básicos.
- `P2_CLIENTES` (40,000 filas: id, nombre, email, ciudad, fecha_alta) en `TBS_P2_DATOS`, e índice `P2_IDX_CLIENTES_NOMBRE` en `TBS_P2_INDICES`.
- `P2_VENTAS` (12,000 filas) con FK a clientes.
- `P3_PITR_DEMO` (10 filas, con columna `creado_en TIMESTAMP`).
- `P3_CARGA` (tabla vacía para la carga concurrente de la fase 2, columnas id, payload, ts).
- Generación de filas con `CONNECT BY LEVEL` o `DBMS_RANDOM`, sin dependencias externas.

Si el equipo aporta los SQL de la bitácora anterior, el agente los adapta; si no, los reescribe.

**Aceptación:** conteos exactos de filas y `SELECT tablespace_name FROM dba_segments WHERE segment_name='P2_IDX_CLIENTES_NOMBRE'` devuelve `TBS_P2_INDICES`.

### Agente D – Fase 1: Data Guard (ASYNC)

**Entrega:** scripts `10_dg_primario.sh`, `11_dg_standby.sh`, `12_dg_broker.sh` y una `check_dg.sh` para la captura.

**Pasos que deben cubrir:**

*Primario (nodo1):*

- `ARCHIVELOG` activado, `FORCE LOGGING`, `FLASHBACK` activado (necesario para reinstate).
- Standby redo logs: mismo tamaño que los online redo logs, un grupo más que ellos.
- Parámetros: `LOG_ARCHIVE_CONFIG='DG_CONFIG=(ORCLCDB,ORCLCDB_STBY)'`, `LOG_ARCHIVE_DEST_2` hacia el standby con `ASYNC NOAFFIRM` y `VALID_FOR=(ONLINE_LOGFILES,PRIMARY_ROLE)`, `FAL_SERVER`, `STANDBY_FILE_MANAGEMENT=AUTO`, `DB_FILE_NAME_CONVERT` / `LOG_FILE_NAME_CONVERT` solo si las rutas difieren.
- Listener con entrada estática para `ORCLCDB_DGMGRL` y `tnsnames.ora` con aliases `ORCLCDB` y `ORCLCDB_STBY` en ambos nodos.
- Copiar el archivo de contraseñas al standby (`orapwORCLCDB`).

*Standby (nodo2):*

- Crear directorios, `init` mínimo, arrancar en `NOMOUNT`.
- Desde nodo1: `rman target sys/... auxiliary sys/...@ORCLCDB_STBY` con `DUPLICATE TARGET DATABASE FOR STANDBY FROM ACTIVE DATABASE DORECOVER SPFILE SET db_unique_name='ORCLCDB_STBY' ... NOFILENAMECHECK;`
- Abrir en `READ ONLY` y arrancar el apply (`ALTER DATABASE RECOVER MANAGED STANDBY DATABASE USING CURRENT LOGFILE DISCONNECT`), o dejar que el Broker lo gestione.

*Broker:*

- `ALTER SYSTEM SET dg_broker_start=TRUE` en ambos.
- `dgmgrl`: `CREATE CONFIGURATION`, `ADD DATABASE`, `ENABLE CONFIGURATION`, `EDIT DATABASE ORCLCDB_STBY SET PROPERTY LogXptMode='ASYNC'`.

**`check_dg.sh` (evidencia de la Fase 1)** imprime con fecha:

- `SHOW CONFIGURATION;` y `SHOW DATABASE ORCLCDB_STBY;` (dgmgrl).
- `SELECT DEST_NAME, STATUS, SYNCHRONIZATION_STATUS FROM V$ARCHIVE_DEST_STATUS;` (primario).
- `SELECT name, value, time_computed FROM V$DATAGUARD_STATS WHERE name IN ('transport lag','apply lag');` (standby).
- Una prueba de latencia: insertar una marca en `P3_CARGA` en el primario y medir cuánto tarda en verse en el standby (abierto en read only con apply en tiempo real).

**Aceptación:** `SHOW CONFIGURATION` dice `SUCCESS`; transport lag y apply lag en segundos o 0; la fila de prueba aparece en el standby.

### Agente E – Fase 2: Backup en caliente y PITR

**Entrega:** `20_carga_concurrente.sh`, `21_backup.sh`, `22_pitr_tabla.sh`, `23_restauracion_completa.sh` (opcional).

**Detalles:**

- `20_carga_concurrente.sh`: bucle en PL/SQL que inserta en `P3_CARGA` (por ejemplo 200,000 filas con `COMMIT` cada 1,000) y que se lanza **antes** del backup y sigue durante él.
- `21_backup.sh`: configurar `CONTROLFILE AUTOBACKUP ON`, `BACKUP DATABASE PLUS ARCHIVELOG FORMAT '/u02/backup/%U'` con medición de tiempo; luego `LIST BACKUP SUMMARY;`, tamaño del backup (`SELECT output_bytes_display FROM v$rman_backup_job_details ORDER BY start_time DESC FETCH FIRST 1 ROWS ONLY;`), `RESTORE DATABASE VALIDATE;` y `VALIDATE BACKUPSET` (el validate **no** cuenta como restauración).
- `22_pitr_tabla.sh` (restauración real + PITR):
  1. Insertar 10 filas nuevas en `P3_PITR_DEMO` con `creado_en = SYSTIMESTAMP` y anotar `SYSTIMESTAMP` y el SCN actual.
  2. Esperar unos segundos; ejecutar el "error humano": `DELETE FROM P3_PITR_DEMO;` + `COMMIT;`, anotando la hora exacta.
  3. Forzar `ALTER SYSTEM ARCHIVE LOG CURRENT;`.
  4. `RECOVER TABLE DBA_USER.P3_PITR_DEMO OF PLUGGABLE DATABASE PRACTICAPDB UNTIL TIME "TO_DATE('<hora justo antes del DELETE>','YYYY-MM-DD HH24:MI:SS')" AUXILIARY DESTINATION '/u02/aux' REMAP TABLE DBA_USER.P3_PITR_DEMO:P3_PITR_DEMO_REC;`
  5. Comparar conteos: `P3_PITR_DEMO` (0) vs `P3_PITR_DEMO_REC` (10).
  - Todo con `time` o `SYSTIMESTAMP` para medir duración y registrar la precisión (hora objetivo vs. hora real del último dato recuperado).
  - Este método **no afecta al standby ni al primario**, y es suficiente para el PITR pedido.
- `23_restauracion_completa.sh` **(opcional, solo si hay tiempo)**: copiar el backup al nodo2 y restaurar una base auxiliar `AUXDB` en `/u02/aux_full` con `DUPLICATE DATABASE TO AUXDB BACKUP LOCATION '/u02/backup' NOFILENAMECHECK;` para tener una restauración completa en un nodo auxiliar. Debe aislarse del standby (otro SID, otra ruta, otro puerto si se abre listener).

**Aceptación:** el backup termina sin errores con la carga en curso; el log muestra los datos recuperados; las horas, SCN y duraciones quedan registradas en `$EVID/fase2.log`.

### Agente F – Fase 3: Switchover

**Entrega:** `30_escritor.sh`, `31_switchover.sh`, `32_verificar.sh`.

- `30_escritor.sh`: proceso cliente que inserta una fila cada 0.5 s en `P3_CARGA` conectándose a `ORCLCDB` con un TNS que lista **ambos** nodos (`ADDRESS_LIST`, `FAILOVER=ON`) y reintenta al fallar. Registra en un archivo cada inserción con timestamp, para medir la **ventana sin escrituras** como el mayor hueco entre inserciones consecutivas.
- `31_switchover.sh`: registra conteos y un checksum previos (`SELECT COUNT(*), SUM(ORA_HASH(payload)) FROM P3_CARGA`), cronometra el inicio, ejecuta `dgmgrl`: `VALIDATE DATABASE ORCLCDB_STBY;` y luego `SWITCHOVER TO ORCLCDB_STBY;`, y registra el fin.
- `32_verificar.sh`: `SHOW CONFIGURATION;` (roles invertidos), conteos y checksums posteriores en el nuevo primario, y comprobación de que no hay pérdida.
- Opcional: `SWITCHOVER TO ORCLCDB;` para volver al estado original (útil para que el compañero de monitoreo/auditoría encuentre nodo1 como primario).

**Aceptación:** roles invertidos correctamente, la ventana sin escrituras queda medida en segundos y el conteo/checksum coincide antes y después.

### Agente G – Documentos y diapositiva

**Entrada:** logs de `$EVID/fase1.log`, `fase2.log`, `fase3.log` y las capturas que tome el humano.

**Entrega:**

1. **Diapositiva resumen** (1 slide) con la tabla de métricas de la sección 8.
2. **DRP** (secciones 4.1.1 a 4.1.5 del enunciado) adaptado a Oracle: RPO/RTO justificados con lo medido, escenarios (fallo del primario → `FAILOVER` o switchover; corrupción lógica → `RECOVER TABLE` / PITR; desastre físico → standby remoto; corrupción de control files → `RESTORE CONTROLFILE FROM AUTOBACKUP`), procedimiento de failover paso a paso con comandos de Broker y calendario de pruebas.
3. **Procedimiento de migración** (4.2): escenario marcado **"Migración de hardware"**, 10–12 pasos con comando, tiempo estimado real y responsable, y plan de rollback (`SWITCHOVER` de vuelta).
4. **Matriz RACI** (4.3) con los roles de la plantilla.
5. **PDF único** con slide, DRP, migración y RACI.

**Reglas:**

- Todo número del documento debe poder rastrearse a una línea de un log; si falta una métrica, el agente la marca como `[PENDIENTE]` en lugar de inventarla.
- Los comandos de los documentos son de Oracle (no copiar los ejemplos de PostgreSQL de la plantilla).
- Respetar la regla de la sección 2 sobre la descripción del ambiente.

## 7. Dejar listo el ambiente para monitoreo y auditoría (sin construirlos)

Solo asegurarse de que:

- La security list conserva los puertos de la sección 6A (9100, 9161, 9090, 3000).
- La base sigue en `ARCHIVELOG` y con auditoría unificada en su configuración por defecto (no deshabilitarla).
- Existe `DBA_USER.P2_CLIENTES` con datos, para auditar `SELECT`.
- Al terminar, el primario vuelve a ser nodo1 y hay un documento breve `README_ambiente.md` con IP, usuarios, servicios, nombres de BD y contraseñas del laboratorio.

## 8. Métricas para la diapositiva

| Métrica | Fuente |
|---|---|
| Tipo de réplica | `ASYNC` (Broker: `LogXptMode`) |
| Latencia de réplica | `V$DATAGUARD_STATS` (transport/apply lag) y la prueba de marca |
| Tamaño del backup en caliente | `v$rman_backup_job_details` |
| Tiempo de restauración | Duración de `RECOVER TABLE` (y de `DUPLICATE` si se hace) |
| Tiempo de inactividad en la migración | Mayor hueco del escritor durante el switchover |
| ¿PITR exacto? | Hora objetivo vs. último dato recuperado |
| Pérdida de datos | Conteo y checksum antes/después |

## 9. Orden de ejecución y tiempos estimados

| Paso | Qué | Quién | Tiempo aprox. |
|---|---|---|---|
| 1 | Subir el RPM 19c al bucket de Object Storage + crear PAR | Agente / Humano | 10 min |
| 2 | Resource Manager: Apply del stack | Humano (agente A) | 10 min |
| 3 | Scripts 01–02 en ambos nodos | Humano (agente B) | 30 min |
| 4 | Script 03 y datos (C) | Humano | 25 min |
| 5 | Data Guard (D) | Humano | 30–45 min |
| 6 | Backup y PITR (E) | Humano | 30 min |
| 7 | Switchover (F) | Humano | 15 min |
| 8 | Documentos (G) | Agente | 30 min |

## 10. Costos y limpieza

- Apagar ambas VMs al terminar cada sesión de trabajo.
- Al entregar todo (y **después** de que el compañero de monitoreo y auditoría termine), ejecutar **Destroy** en Resource Manager para eliminar el stack completo.
- Antes de destruir, descargar `$EVID` y los PDFs a una PC.

## 11. Riesgos conocidos

- `runInstaller` de 19.3 en OL8 puede quejarse de prerrequisitos: usar `CV_ASSUME_DISTID` y `-ignorePrereqFailure`.
- Capacidad de `E5.Flex` en la región: usar `E4.Flex` como respaldo.
- Memoria: 12 GB alcanzan para una base de 4 GB de SGA; no subir los valores sin necesidad.
- Si la restauración completa opcional compite por recursos con el standby, omitirla.

## 12. Pendientes por confirmar con el equipo

1. Qué incluye exactamente su parte de entrega: diapositiva resumen únicamente, o también DRP, migración y RACI (este spec asume que **todo** lo anterior).
2. Si el profesor exige un nodo adicional como destino de la migración.
3. Región y compartimento de la cuenta nueva, para que el agente A los use como valores por defecto.
