#!/usr/bin/env bash
# 06_verificar_datos.sh - Verificación de datos de práctica en PRACTICAPDB (oracle, solo nodo1)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(whoami)" != "oracle" ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como usuario oracle." >&2
  exit 1
fi

source /home/oracle/env.sh

echo "[$(ts)] === Verificación Fase C en $(hostname -s) ==="
sqlplus -s / as sysdba <<'EOF'
SET LINESIZE 180 PAGESIZE 100
COLUMN tablespace_name FORMAT A20
COLUMN file_name FORMAT A58
COLUMN segment_name FORMAT A28
COLUMN tabla FORMAT A20

SELECT name, log_mode FROM v$database;

ALTER SESSION SET CONTAINER = PRACTICAPDB;

SELECT tablespace_name, file_name, ROUND(bytes/1024/1024, 2) AS size_mb
FROM dba_data_files
WHERE tablespace_name IN ('TBS_P2_DATOS', 'TBS_P2_INDICES')
ORDER BY tablespace_name;

SELECT 'P2_CLIENTES' AS tabla, COUNT(*) AS filas FROM DBA_USER.P2_CLIENTES
UNION ALL
SELECT 'P2_VENTAS', COUNT(*) FROM DBA_USER.P2_VENTAS
UNION ALL
SELECT 'P3_PITR_DEMO', COUNT(*) FROM DBA_USER.P3_PITR_DEMO
UNION ALL
SELECT 'P3_CARGA', COUNT(*) FROM DBA_USER.P3_CARGA;

SELECT owner, segment_name, segment_type, tablespace_name
FROM dba_segments
WHERE owner = 'DBA_USER'
  AND segment_name = 'P2_IDX_CLIENTES_NOMBRE';
EXIT;
EOF
