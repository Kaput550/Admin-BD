#!/usr/bin/env bash
# 10_dg_primario.sh - Prepara el nodo primario ORCLCDB para Data Guard (oracle, solo nodo1)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

if [[ "$(hostname -s)" != "nodo1" ]]; then
  echo "[$(ts)] ERROR: 10_dg_primario.sh solo debe ejecutarse en nodo1." >&2
  exit 1
fi

source /home/oracle/env.sh
mkdir -p "${EVID}"
LOG_FILE="${EVID}/fase1_primario.log"

{
  echo "[$(ts)] === Preparando primario ORCLCDB en nodo1 ==="

  # 1. Configurar listener.ora con entrada estática ORCLCDB_DGMGRL para Broker
  LISTENER_ORA="${ORACLE_HOME}/network/admin/listener.ora"
  cat > "${LISTENER_ORA}" <<EOF
LISTENER =
  (DESCRIPTION_LIST =
    (DESCRIPTION =
      (ADDRESS = (PROTOCOL = TCP)(HOST = nodo1)(PORT = 1521))
      (ADDRESS = (PROTOCOL = IPC)(KEY = EXTPROC1521))
    )
  )

SID_LIST_LISTENER =
  (SID_LIST =
    (SID_DESC =
      (GLOBAL_DBNAME = ORCLCDB_DGMGRL)
      (ORACLE_HOME = ${ORACLE_HOME})
      (SID_NAME = ORCLCDB)
    )
  )
EOF
  lsnrctl reload || { lsnrctl stop || true; lsnrctl start; }

  # 2. Configurar tnsnames.ora con aliases ORCLCDB y ORCLCDB_STBY
  TNSNAMES_ORA="${ORACLE_HOME}/network/admin/tnsnames.ora"
  cat > "${TNSNAMES_ORA}" <<'EOF'
ORCLCDB =
  (DESCRIPTION =
    (ADDRESS = (PROTOCOL = TCP)(HOST = nodo1)(PORT = 1521))
    (CONNECT_DATA =
      (SERVER = DEDICATED)
      (SERVICE_NAME = ORCLCDB)
    )
  )

ORCLCDB_STBY =
  (DESCRIPTION =
    (ADDRESS = (PROTOCOL = TCP)(HOST = nodo2)(PORT = 1521))
    (CONNECT_DATA =
      (SERVER = DEDICATED)
      (SERVICE_NAME = ORCLCDB_STBY)
    )
  )

LISTENER_ORCLCDB =
  (ADDRESS = (PROTOCOL = TCP)(HOST = nodo1)(PORT = 1521))
EOF

  # 3. Activar ARCHIVELOG (requiere reinicio en MOUNT si está en NOARCHIVELOG)
  LOG_MODE="$(sqlplus -s / as sysdba <<'EOF' | tr -d '[:space:]'
SET HEADING OFF FEEDBACK OFF PAGESIZE 0
SELECT log_mode FROM v$database;
EXIT;
EOF
)"
  echo "[$(ts)] LOG_MODE actual: ${LOG_MODE}"
  if [[ "${LOG_MODE}" != "ARCHIVELOG" ]]; then
    echo "[$(ts)] Reiniciando ORCLCDB para activar ARCHIVELOG..."
    sqlplus -s / as sysdba <<'EOF'
WHENEVER SQLERROR EXIT SQL.SQLCODE
SHUTDOWN IMMEDIATE;
STARTUP MOUNT;
ALTER DATABASE ARCHIVELOG;
ALTER DATABASE OPEN;
WHENEVER SQLERROR CONTINUE
ALTER PLUGGABLE DATABASE PRACTICAPDB OPEN;
EXIT;
EOF
  fi

  # 4. Activar FORCE LOGGING y FLASHBACK ON
  sqlplus -s / as sysdba <<'EOF'
WHENEVER SQLERROR EXIT SQL.SQLCODE
ALTER DATABASE FORCE LOGGING;
ALTER DATABASE FLASHBACK ON;
EXIT;
EOF

  # 5. Consultar V$LOG y crear Standby Redo Logs (mismo tamaño que ORL, un grupo más)
  ORL_INFO="$(sqlplus -s / as sysdba <<'EOF' | tr -d '\r' | grep -E '^[0-9]+'
SET HEADING OFF FEEDBACK OFF PAGESIZE 0
SELECT COUNT(*) || ':' || MAX(bytes) || ':' || MAX(group#) FROM v$log;
EXIT;
EOF
)"
  ORL_CNT="${ORL_INFO%%:*}"
  REST="${ORL_INFO#*:}"
  ORL_BYTES="${REST%%:*}"
  MAX_GRP="${REST#*:}"
  SRL_NEEDED=$((ORL_CNT + 1))

  SRL_EXIST="$(sqlplus -s / as sysdba <<'EOF' | tr -d '[:space:]'
SET HEADING OFF FEEDBACK OFF PAGESIZE 0
SELECT COUNT(*) FROM v$standby_log;
EXIT;
EOF
)"
  echo "[$(ts)] Online Redo Logs: ${ORL_CNT} grupos de ${ORL_BYTES} bytes. Standby Redo Logs existentes: ${SRL_EXIST}."

  if [[ "${SRL_EXIST}" -lt "${SRL_NEEDED}" ]]; then
    echo "[$(ts)] Creando ${SRL_NEEDED} Standby Redo Logs de ${ORL_BYTES} bytes..."
    SQL_SRL=""
    for i in $(seq 1 "${SRL_NEEDED}"); do
      GRP=$((MAX_GRP + i))
      GRP_PAD="$(printf "%02d" "${GRP}")"
      SQL_SRL="${SQL_SRL}ALTER DATABASE ADD STANDBY LOGFILE THREAD 1 GROUP ${GRP} ('/u02/oradata/ORCLCDB/standby_redo${GRP_PAD}.log') SIZE ${ORL_BYTES};"$'\n'
    done
    sqlplus -s / as sysdba <<EOF
WHENEVER SQLERROR EXIT SQL.SQLCODE
${SQL_SRL}
EXIT;
EOF
  fi

  # 6. Configurar parámetros Data Guard en SPFILE
  sqlplus -s / as sysdba <<'EOF'
WHENEVER SQLERROR EXIT SQL.SQLCODE
ALTER SYSTEM SET LOG_ARCHIVE_CONFIG='DG_CONFIG=(ORCLCDB,ORCLCDB_STBY)' SCOPE=BOTH;
ALTER SYSTEM SET LOG_ARCHIVE_DEST_1='LOCATION=USE_DB_RECOVERY_FILE_DEST VALID_FOR=(ALL_LOGFILES,ALL_ROLES) DB_UNIQUE_NAME=ORCLCDB' SCOPE=BOTH;
ALTER SYSTEM SET LOG_ARCHIVE_DEST_2='SERVICE=ORCLCDB_STBY ASYNC NOAFFIRM VALID_FOR=(ONLINE_LOGFILES,PRIMARY_ROLE) DB_UNIQUE_NAME=ORCLCDB_STBY' SCOPE=BOTH;
ALTER SYSTEM SET LOG_ARCHIVE_DEST_STATE_2=ENABLE SCOPE=BOTH;
ALTER SYSTEM SET FAL_SERVER='ORCLCDB_STBY' SCOPE=BOTH;
ALTER SYSTEM SET FAL_CLIENT='ORCLCDB' SCOPE=BOTH;
ALTER SYSTEM SET STANDBY_FILE_MANAGEMENT=AUTO SCOPE=BOTH;
ALTER SYSTEM SET DB_RECOVERY_FILE_DEST_SIZE=30G SCOPE=BOTH;
ALTER SYSTEM SET LOCAL_LISTENER='(ADDRESS=(PROTOCOL=TCP)(HOST=nodo1)(PORT=1521))' SCOPE=BOTH;
ALTER SYSTEM REGISTER;
EXIT;
EOF

  # 7. Verificación de estado del primario
  sqlplus -s / as sysdba <<'EOF'
SET LINESIZE 180 PAGESIZE 100
SELECT name, db_unique_name, open_mode, log_mode, force_logging, flashback_on FROM v$database;
SELECT con_id, name, open_mode FROM v$pdbs;
SHOW PARAMETER db_recovery_file_dest_size
SHOW PARAMETER log_archive_dest_2
SHOW PARAMETER fal_server
SELECT group#, bytes, status FROM v$log ORDER BY group#;
SELECT group#, thread#, bytes, status FROM v$standby_log ORDER BY group#;
EXIT;
EOF

  echo "[$(ts)] Primario ORCLCDB preparado correctamente."
} 2>&1 | tee -a "${LOG_FILE}"
