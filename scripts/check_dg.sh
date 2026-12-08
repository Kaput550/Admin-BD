#!/usr/bin/env bash
# check_dg.sh - Evidencia de Fase 1 (Data Guard ASYNC) por secciones para capturas
# Uso: check_dg.sh [broker|dest|lag|marca|all]
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

source /home/oracle/env.sh
SECTION="${1:-all}"

CMD_FILE="/tmp/.check_dg_$$.cmd"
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

run_broker() {
  echo "[$(ts)] === 1. Data Guard Broker (SHOW CONFIGURATION / SHOW DATABASE) ==="
  dgmgrl -silent <<EOF | mask_pwd
CONNECT sys/"${ORACLE_PWD}"@ORCLCDB
SHOW CONFIGURATION;
SHOW DATABASE 'ORCLCDB_STBY';
EXIT;
EOF
}

run_dest() {
  echo "[$(ts)] === 2. Estado de destinos en Primario (V\$ARCHIVE_DEST_STATUS) ==="
  umask 077
  cat > "${CMD_FILE}" <<EOF
CONNECT sys/"${ORACLE_PWD}"@ORCLCDB AS SYSDBA
SET LINESIZE 180 PAGESIZE 100
COLUMN dest_name FORMAT A22
COLUMN status FORMAT A12
COLUMN synchronization_status FORMAT A24
COLUMN destination FORMAT A20
SELECT dest_id, dest_name, status, synchronization_status, destination
FROM v\$archive_dest_status
WHERE status <> 'INACTIVE'
ORDER BY dest_id;
EXIT;
EOF
  chmod 600 "${CMD_FILE}"
  sqlplus -s /nolog @"${CMD_FILE}" | mask_pwd
  rm -f "${CMD_FILE}"
}

run_lag() {
  echo "[$(ts)] === 3. Lag en Standby (V\$DATAGUARD_STATS) ==="
  umask 077
  cat > "${CMD_FILE}" <<EOF
CONNECT sys/"${ORACLE_PWD}"@ORCLCDB_STBY AS SYSDBA
SET LINESIZE 180 PAGESIZE 100
COLUMN name FORMAT A20
COLUMN value FORMAT A20
COLUMN time_computed FORMAT A25
SELECT name, value, time_computed
FROM v\$dataguard_stats
WHERE name IN ('transport lag', 'apply lag');
EXIT;
EOF
  chmod 600 "${CMD_FILE}"
  sqlplus -s /nolog @"${CMD_FILE}" | mask_pwd
  rm -f "${CMD_FILE}"
}

run_marca() {
  echo "[$(ts)] === 4. Prueba de latencia (inserción en P3_CARGA en primario -> lectura en standby) ==="
  MARCA="DG_PRUEBA_$(date -u +%Y%m%d_%H%M%S)"

  umask 077
  cat > "${CMD_FILE}" <<EOF
CONNECT sys/"${ORACLE_PWD}"@ORCLCDB AS SYSDBA
ALTER SESSION SET CONTAINER = PRACTICAPDB;
INSERT INTO DBA_USER.P3_CARGA (payload) VALUES ('${MARCA}');
COMMIT;
SET LINESIZE 180
COLUMN payload FORMAT A30
COLUMN ts FORMAT A32
SELECT id, payload, TO_CHAR(ts, 'YYYY-MM-DD HH24:MI:SS.FF3') AS ts_primario
FROM DBA_USER.P3_CARGA
WHERE payload = '${MARCA}';
EXIT;
EOF
  chmod 600 "${CMD_FILE}"
  T_INS="$(date -u +"%Y-%m-%dT%H:%M:%S.%3NZ")"
  echo "[${T_INS}] Marca insertada en primario (nodo1): ${MARCA}"
  sqlplus -s /nolog @"${CMD_FILE}" | mask_pwd
  rm -f "${CMD_FILE}"

  # Sondear en standby hasta que la fila sea visible
  FOUND=0
  for attempt in $(seq 1 30); do
    umask 077
    cat > "${CMD_FILE}" <<EOF
CONNECT sys/"${ORACLE_PWD}"@ORCLCDB_STBY AS SYSDBA
ALTER SESSION SET CONTAINER = PRACTICAPDB;
SET HEADING OFF FEEDBACK OFF PAGESIZE 0
SELECT COUNT(*) FROM DBA_USER.P3_CARGA WHERE payload = '${MARCA}';
EXIT;
EOF
    chmod 600 "${CMD_FILE}"
    CNT="$(sqlplus -s /nolog @"${CMD_FILE}" | tr -d '[:space:]')"
    rm -f "${CMD_FILE}"
    if [[ "${CNT}" == "1" ]]; then
      T_VIS="$(date -u +"%Y-%m-%dT%H:%M:%S.%3NZ")"
      FOUND=1
      break
    fi
    sleep 1
  done

  if [[ "${FOUND}" -eq 1 ]]; then
    echo "[${T_VIS}] Marca visible en standby (nodo2) en intento #${attempt}."
    umask 077
    cat > "${CMD_FILE}" <<EOF
CONNECT sys/"${ORACLE_PWD}"@ORCLCDB_STBY AS SYSDBA
ALTER SESSION SET CONTAINER = PRACTICAPDB;
SET LINESIZE 180
COLUMN payload FORMAT A30
COLUMN ts_standby FORMAT A32
SELECT id, payload, TO_CHAR(ts, 'YYYY-MM-DD HH24:MI:SS.FF3') AS ts_standby
FROM DBA_USER.P3_CARGA
WHERE payload = '${MARCA}';
EXIT;
EOF
    chmod 600 "${CMD_FILE}"
    sqlplus -s /nolog @"${CMD_FILE}" | mask_pwd
    rm -f "${CMD_FILE}"
  else
    echo "[$(ts)] ADVERTENCIA: La marca ${MARCA} no apareció en standby tras 30s." >&2
    exit 1
  fi
}

case "${SECTION}" in
  broker) run_broker ;;
  dest)   run_dest ;;
  lag)    run_lag ;;
  marca)  run_marca ;;
  all)
    run_broker
    run_dest
    run_lag
    run_marca
    ;;
  *)
    echo "Uso: $0 [broker|dest|lag|marca|all]" >&2
    exit 1
    ;;
esac
