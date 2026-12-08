#!/usr/bin/env bash
# 11b_rman_duplicate.sh - Ejecuta RMAN DUPLICATE FROM ACTIVE DATABASE hacia ORCLCDB_STBY (oracle, solo nodo1)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

if [[ "$(hostname -s)" != "nodo1" ]]; then
  echo "[$(ts)] ERROR: 11b_rman_duplicate.sh solo debe ejecutarse en nodo1." >&2
  exit 1
fi

source /home/oracle/env.sh
mkdir -p "${EVID}"
LOG_FILE="${EVID}/fase1_duplicate.log"

CMD_FILE="/tmp/.rman_dup_$$.cmd"
cleanup() {
  rm -f "${CMD_FILE}"
}
trap cleanup EXIT

mask_pwd() {
  if [[ -n "${ORACLE_PWD:-}" ]]; then
    sed "s|${ORACLE_PWD}|***MASKED***|g"
  else
    cat
  fi
}

{
  echo "[$(ts)] Verificando conectividad TNS hacia ORCLCDB_STBY..."
  tnsping ORCLCDB_STBY

  umask 077
  cat > "${CMD_FILE}" <<EOF
CONNECT TARGET sys/"${ORACLE_PWD}"@ORCLCDB
CONNECT AUXILIARY sys/"${ORACLE_PWD}"@ORCLCDB_STBY
RUN {
  ALLOCATE CHANNEL prmy1 TYPE DISK;
  ALLOCATE AUXILIARY CHANNEL stby1 TYPE DISK;
  DUPLICATE TARGET DATABASE
    FOR STANDBY
    FROM ACTIVE DATABASE
    DORECOVER
    SPFILE
      SET db_unique_name='ORCLCDB_STBY'
      SET local_listener='(ADDRESS=(PROTOCOL=TCP)(HOST=nodo2)(PORT=1521))'
      SET log_archive_config='DG_CONFIG=(ORCLCDB,ORCLCDB_STBY)'
      SET log_archive_dest_1='LOCATION=USE_DB_RECOVERY_FILE_DEST VALID_FOR=(ALL_LOGFILES,ALL_ROLES) DB_UNIQUE_NAME=ORCLCDB_STBY'
      SET log_archive_dest_2='SERVICE=ORCLCDB ASYNC NOAFFIRM VALID_FOR=(ONLINE_LOGFILES,PRIMARY_ROLE) DB_UNIQUE_NAME=ORCLCDB'
      SET fal_server='ORCLCDB'
      SET fal_client='ORCLCDB_STBY'
      SET standby_file_management='AUTO'
    NOFILENAMECHECK;
}
EXIT;
EOF
  chmod 600 "${CMD_FILE}"

  START_TS="$(ts)"
  SECONDS=0
  echo "[${START_TS}] Iniciando RMAN DUPLICATE FOR STANDBY FROM ACTIVE DATABASE..."
  rman cmdfile="${CMD_FILE}"
  ELAPSED="${SECONDS}"
  END_TS="$(ts)"
  rm -f "${CMD_FILE}"

  echo "[${END_TS}] RMAN DUPLICATE completado en ${ELAPSED} segundos (inicio: ${START_TS}, fin: ${END_TS})."
} 2>&1 | mask_pwd | tee -a "${LOG_FILE}"
