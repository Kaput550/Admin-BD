#!/usr/bin/env bash
# 04_verificar.sh - Verificación de instancia, PDBs y listener (ejecutar como oracle)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

source /home/oracle/env.sh

echo "[$(ts)] === Verificación en $(hostname -s) ==="
echo "--- /etc/oratab ---"
grep -v '^#' /etc/oratab | grep -v '^$' || true
echo "--- Estado del Listener ---"
lsnrctl status

if pgrep -f "^ora_pmon_${ORACLE_SID}([[:space:]]|$)" >/dev/null 2>&1; then
  echo "--- Estado de la Base de Datos (${ORACLE_SID}) ---"
  sqlplus -s / as sysdba <<'EOF'
SET LINESIZE 180 PAGESIZE 100
COLUMN banner_full FORMAT A75
COLUMN name FORMAT A15
COLUMN db_unique_name FORMAT A18
COLUMN open_mode FORMAT A18
SELECT banner_full FROM v$version;
SELECT name, db_unique_name, open_mode, log_mode, flashback_on FROM v$database;
SELECT con_id, name, open_mode FROM v$pdbs;
SHOW PARAMETER memory_target
SHOW PARAMETER sga_target
SHOW PARAMETER sga_max_size
SHOW PARAMETER pga_aggregate_target
SHOW PARAMETER db_recovery_file_dest
EXIT;
EOF
else
  echo "[$(ts)] Nota: En $(hostname -s) solo está instalado el software (sin instancia activa, esperado en standby antes de Fase 1)."
fi
