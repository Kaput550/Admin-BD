#!/usr/bin/env bash
# 05_cargar_datos.sh - Ejecuta sql/05_datos.sql en PRACTICAPDB (oracle, solo nodo1)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

if [[ "$(hostname -s)" != "nodo1" ]]; then
  echo "[$(ts)] ERROR: 05_cargar_datos.sh solo debe ejecutarse en nodo1." >&2
  exit 1
fi

source /home/oracle/env.sh
mkdir -p "${EVID}"

SQL_FILE="/home/oracle/sql/05_datos.sql"
if [[ ! -f "$SQL_FILE" ]]; then
  echo "[$(ts)] ERROR: No existe $SQL_FILE" >&2
  exit 1
fi

echo "[$(ts)] Ejecutando 05_datos.sql en PRACTICAPDB (nodo1)..."
sqlplus -s / as sysdba "@${SQL_FILE}" "${ORACLE_PWD}" | \
  sed "s|${ORACLE_PWD}|***MASKED***|g" | \
  tee -a "${EVID}/faseC_carga.log"

echo "[$(ts)] Carga de datos completada en PRACTICAPDB."
