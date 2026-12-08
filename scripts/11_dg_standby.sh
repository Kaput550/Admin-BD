#!/usr/bin/env bash
# 11_dg_standby.sh - Prepara el nodo standby ORCLCDB_STBY en NOMOUNT (oracle, solo nodo2)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

if [[ "$(hostname -s)" != "nodo2" ]]; then
  echo "[$(ts)] ERROR: 11_dg_standby.sh solo debe ejecutarse en nodo2." >&2
  exit 1
fi

source /home/oracle/env.sh
mkdir -p "${EVID}"
LOG_FILE="${EVID}/fase1_standby.log"

{
  echo "[$(ts)] === Preparando standby ORCLCDB_STBY en nodo2 ==="

  # 1. Verificar archivo de contraseñas copiado desde nodo1
  if [[ ! -f "${ORACLE_HOME}/dbs/orapwORCLCDB" ]]; then
    echo "[$(ts)] ERROR: Falta ${ORACLE_HOME}/dbs/orapwORCLCDB en nodo2." >&2
    exit 1
  fi

  # 2. Crear estructura de directorios idéntica al primario
  mkdir -p /u02/oradata/ORCLCDB/PRACTICAPDB \
           /u02/fra/ORCLCDB \
           /u02/fra/ORCLCDB_STBY \
           /opt/oracle/admin/ORCLCDB/adump

  # 3. Configurar listener.ora con entrada estática ORCLCDB_STBY_DGMGRL
  LISTENER_ORA="${ORACLE_HOME}/network/admin/listener.ora"
  cat > "${LISTENER_ORA}" <<EOF
LISTENER =
  (DESCRIPTION_LIST =
    (DESCRIPTION =
      (ADDRESS = (PROTOCOL = TCP)(HOST = nodo2)(PORT = 1521))
      (ADDRESS = (PROTOCOL = IPC)(KEY = EXTPROC1521))
    )
  )

SID_LIST_LISTENER =
  (SID_LIST =
    (SID_DESC =
      (GLOBAL_DBNAME = ORCLCDB_STBY_DGMGRL)
      (ORACLE_HOME = ${ORACLE_HOME})
      (SID_NAME = ORCLCDB)
    )
    (SID_DESC =
      (GLOBAL_DBNAME = ORCLCDB_STBY)
      (ORACLE_HOME = ${ORACLE_HOME})
      (SID_NAME = ORCLCDB)
    )
  )
EOF
  lsnrctl reload || { lsnrctl stop || true; lsnrctl start; }

  # 4. Configurar tnsnames.ora con ambos aliases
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
      (UR = A)
    )
  )
EOF

  # 5. Crear initORCLCDB.ora mínimo y arrancar en NOMOUNT si no está activa
  INIT_FILE="${ORACLE_HOME}/dbs/initORCLCDB.ora"
  cat > "${INIT_FILE}" <<'EOF'
db_name='ORCLCDB'
db_unique_name='ORCLCDB_STBY'
memory_target=0
sga_target=4096M
pga_aggregate_target=1024M
enable_pluggable_database=true
db_recovery_file_dest='/u02/fra'
db_recovery_file_dest_size=30G
audit_file_dest='/opt/oracle/admin/ORCLCDB/adump'
EOF

  if ! pgrep -f "^ora_pmon_${ORACLE_SID}([[:space:]]|$)" >/dev/null 2>&1; then
    echo "[$(ts)] Iniciando instancia auxiliar en NOMOUNT..."
    sqlplus -s / as sysdba <<EOF
WHENEVER SQLERROR EXIT SQL.SQLCODE
STARTUP NOMOUNT PFILE='${INIT_FILE}';
EXIT;
EOF
  else
    echo "[$(ts)] Instancia ${ORACLE_SID} ya activa en nodo2."
  fi

  # 6. Registrar en /etc/oratab si no existe
  if ! grep -q "^ORCLCDB:" /etc/oratab; then
    echo "ORCLCDB:${ORACLE_HOME}:N" >> /etc/oratab
  fi

  lsnrctl status
  echo "[$(ts)] Standby preparado en NOMOUNT en nodo2."
} 2>&1 | tee -a "${LOG_FILE}"
