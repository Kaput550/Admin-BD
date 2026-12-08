#!/usr/bin/env bash
# 11c_abrir_standby.sh - Abre ORCLCDB_STBY en READ ONLY, activa FLASHBACK y Real-Time Apply (oracle, solo nodo2)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

if [[ "$(hostname -s)" != "nodo2" ]]; then
  echo "[$(ts)] ERROR: 11c_abrir_standby.sh solo debe ejecutarse en nodo2." >&2
  exit 1
fi

source /home/oracle/env.sh
mkdir -p "${EVID}"
LOG_FILE="${EVID}/fase1_standby.log"

{
  echo "[$(ts)] === Configurando READ ONLY + FLASHBACK + Real-Time Apply en ORCLCDB_STBY ==="
  sqlplus -s / as sysdba <<'EOF'
WHENEVER SQLERROR EXIT SQL.SQLCODE
ALTER DATABASE FLASHBACK ON;
ALTER DATABASE OPEN READ ONLY;
WHENEVER SQLERROR CONTINUE
ALTER PLUGGABLE DATABASE ALL OPEN READ ONLY;
WHENEVER SQLERROR EXIT SQL.SQLCODE
ALTER DATABASE RECOVER MANAGED STANDBY DATABASE USING CURRENT LOGFILE DISCONNECT FROM SESSION;
SET LINESIZE 180
SELECT name, db_unique_name, database_role, open_mode, flashback_on FROM v$database;
SELECT con_id, name, open_mode FROM v$pdbs;
SELECT process, status, sequence# FROM v$managed_standby WHERE process IN ('RFS','MRP0');
EXIT;
EOF
  echo "[$(ts)] Standby ORCLCDB_STBY abierto en READ ONLY con Real-Time Apply."
} 2>&1 | tee -a "${LOG_FILE}"
