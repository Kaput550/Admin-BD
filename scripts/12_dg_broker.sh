#!/usr/bin/env bash
# 12_dg_broker.sh - Configura Data Guard Broker en modo ASYNC (oracle, solo nodo1)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

if [[ "$(hostname -s)" != "nodo1" ]]; then
  echo "[$(ts)] ERROR: 12_dg_broker.sh solo debe ejecutarse en nodo1." >&2
  exit 1
fi

source /home/oracle/env.sh
mkdir -p "${EVID}"
LOG_FILE="${EVID}/fase1_broker.log"

CMD_FILE="/tmp/.dgmgrl_cfg_$$.cmd"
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
  echo "[$(ts)] === Configurando Data Guard Broker (LogXptMode=ASYNC) ==="

  # Activar dg_broker_start=TRUE en primario (y asegurar en standby via TNS)
  sqlplus -s / as sysdba <<'EOF'
WHENEVER SQLERROR EXIT SQL.SQLCODE
ALTER SYSTEM SET dg_broker_start=TRUE SCOPE=BOTH;
EXIT;
EOF

  umask 077
  cat > "${CMD_FILE}" <<EOF
CONNECT sys/"${ORACLE_PWD}"@ORCLCDB_STBY AS SYSDBA
WHENEVER SQLERROR EXIT SQL.SQLCODE
ALTER SYSTEM SET dg_broker_start=TRUE SCOPE=BOTH;
EXIT;
EOF
  chmod 600 "${CMD_FILE}"
  sqlplus -s /nolog @"${CMD_FILE}"
  rm -f "${CMD_FILE}"

  echo "[$(ts)] Esperando 8s para inicio de procesos DMON..."
  sleep 8

  # Configurar Broker vía stdin sin exponer contraseña en ps
  dgmgrl -silent <<EOF
CONNECT sys/"${ORACLE_PWD}"@ORCLCDB
CREATE CONFIGURATION 'dg_orclcdb' AS PRIMARY DATABASE IS 'ORCLCDB' CONNECT IDENTIFIER IS 'ORCLCDB';
ADD DATABASE 'ORCLCDB_STBY' AS CONNECT IDENTIFIER IS 'ORCLCDB_STBY' MAINTAINED AS PHYSICAL;
EDIT DATABASE 'ORCLCDB' SET PROPERTY 'LogXptMode'='ASYNC';
EDIT DATABASE 'ORCLCDB_STBY' SET PROPERTY 'LogXptMode'='ASYNC';
ENABLE CONFIGURATION;
EXIT;
EOF

  echo "[$(ts)] Esperando 15s para sincronización de estado del Broker..."
  sleep 15

  dgmgrl -silent <<EOF
CONNECT sys/"${ORACLE_PWD}"@ORCLCDB
SHOW CONFIGURATION;
SHOW DATABASE 'ORCLCDB_STBY';
EXIT;
EOF

  echo "[$(ts)] Data Guard Broker configurado correctamente."
} 2>&1 | mask_pwd | tee -a "${LOG_FILE}"
