#!/usr/bin/env bash
# 03_crear_base.sh - Creación de CDB ORCLCDB + PDB PRACTICAPDB con dbca -silent (oracle, solo nodo1)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

if [[ "$(hostname -s)" != "nodo1" ]]; then
  echo "[$(ts)] ERROR: 03_crear_base.sh solo debe ejecutarse en nodo1." >&2
  exit 1
fi

source /home/oracle/env.sh
mkdir -p "${EVID}"
LOG_FILE="${EVID}/faseB_dbca.log"

mask_pwd() {
  if [[ -n "${ORACLE_PWD:-}" ]]; then
    sed "s|${ORACLE_PWD}|***MASKED***|g"
  else
    cat
  fi
}

{
echo "[$(ts)] Verificando listener en nodo1..."
if [[ ! -f "$ORACLE_HOME/network/admin/listener.ora" ]]; then
  netca -silent -responseFile "$ORACLE_HOME/assistants/netca/netca.rsp"
else
  lsnrctl status >/dev/null 2>&1 || lsnrctl start
fi

if pgrep -f "^ora_pmon_${ORACLE_SID}([[:space:]]|$)" >/dev/null 2>&1; then
  echo "[$(ts)] La instancia ${ORACLE_SID} ya está en ejecución; se omite dbca."
else
  echo "[$(ts)] Creando base de datos CDB ${ORACLE_SID} y PDB PRACTICAPDB con dbca -silent (AUTO_SGA: 4G SGA / 1G PGA)..."
  printf '%s\n%s\n%s\n' "${ORACLE_PWD}" "${ORACLE_PWD}" "${ORACLE_PWD}" | \
  dbca -silent -createDatabase \
    -templateName General_Purpose.dbc \
    -gdbname "${ORACLE_SID}" \
    -sid "${ORACLE_SID}" \
    -createAsContainerDatabase true \
    -numberOfPDBs 1 \
    -pdbName PRACTICAPDB \
    -databaseType MULTIPURPOSE \
    -storageType FS \
    -datafileDestination /u02/oradata \
    -recoveryAreaDestination /u02/fra \
    -recoveryAreaSize 20480 \
    -characterSet AL32UTF8 \
    -nationalCharacterSet AL16UTF16 \
    -redoLogFileSize 200 \
    -memoryMgmtType AUTO_SGA \
    -initParams sga_target=4096M,pga_aggregate_target=1024M \
    -emConfiguration NONE \
    -ignorePreReqs
fi

echo "[$(ts)] Abriendo PRACTICAPDB (si aplica) y guardando estado..."
sqlplus -s / as sysdba <<'EOF'
WHENEVER SQLERROR CONTINUE
ALTER PLUGGABLE DATABASE PRACTICAPDB OPEN;
WHENEVER SQLERROR EXIT SQL.SQLCODE
ALTER PLUGGABLE DATABASE PRACTICAPDB SAVE STATE;
EXIT;
EOF

echo "[$(ts)] Creación de base de datos completada en nodo1."
} 2>&1 | mask_pwd | tee -a "$LOG_FILE"
