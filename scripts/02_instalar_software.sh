#!/usr/bin/env bash
# 02_instalar_software.sh - Instalación de Oracle 19c EE vía RPM sin ejecutar configure (root en ambos nodos)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(id -u)" -ne 0 ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como root." >&2
  exit 1
fi

PAR_FILE="/tmp/.rpm_par_url"
cleanup() {
  rm -f "$PAR_FILE"
}
trap cleanup EXIT

PAR_URL="${1:-${RPM_PAR_URL:-}}"
if [[ -z "$PAR_URL" && -f "$PAR_FILE" ]]; then
  PAR_URL="$(tr -d '\r\n' < "$PAR_FILE")"
  rm -f "$PAR_FILE"
fi
RPM_PATH="/tmp/oracle-database-ee-19c-1.0-1.x86_64.rpm"
EXPECTED_SHA256="c519397aea7af9f097cbde6597783f17964e5d53ea3fd90da042d4b65d379652"

echo "[$(ts)] Iniciando instalación de software Oracle 19c EE en $(hostname -s)..."

if rpm -q oracle-database-ee-19c >/dev/null 2>&1; then
  echo "[$(ts)] El paquete oracle-database-ee-19c ya está instalado."
else
  # Verificar si el RPM ya fue descargado y coincide su hash
  NEED_DOWNLOAD=1
  if [[ -f "$RPM_PATH" ]]; then
    ACTUAL_SHA256="$(sha256sum "$RPM_PATH" | awk '{print $1}')"
    if [[ "$ACTUAL_SHA256" == "$EXPECTED_SHA256" ]]; then
      echo "[$(ts)] RPM ya presente en $RPM_PATH con SHA256 válido."
      NEED_DOWNLOAD=0
    else
      echo "[$(ts)] SHA256 inválido en $RPM_PATH; se descargará nuevamente."
      rm -f "$RPM_PATH"
    fi
  fi

  if [[ "$NEED_DOWNLOAD" -eq 1 ]]; then
    if [[ -z "$PAR_URL" ]]; then
      echo "[$(ts)] ERROR: Falta la URL de la PAR (argumento 1 o variable RPM_PAR_URL)." >&2
      exit 1
    fi
    echo "[$(ts)] Descargando RPM desde Object Storage (PAR oculta)..."
    curl -fsSL --retry 3 --retry-delay 5 -o "$RPM_PATH" "$PAR_URL"
    ACTUAL_SHA256="$(sha256sum "$RPM_PATH" | awk '{print $1}')"
    if [[ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]]; then
      echo "[$(ts)] ERROR: SHA256 no coincide ($ACTUAL_SHA256 != $EXPECTED_SHA256)." >&2
      exit 1
    fi
    echo "[$(ts)] SHA256 verificado correctamente."
  fi

  # Instalar únicamente el software (NO ejecutar /etc/init.d/oracledb_ORCLCDB-19c configure)
  echo "[$(ts)] Ejecutando dnf localinstall -y $RPM_PATH..."
  dnf localinstall -y "$RPM_PATH"

  # Limpiar RPM temporal tras verificar instalación para liberar espacio en /
  if rpm -q oracle-database-ee-19c >/dev/null 2>&1; then
    rm -f "$RPM_PATH"
    echo "[$(ts)] RPM instalado y archivo temporal eliminado."
  fi
fi

# Verificar ruta real de ORACLE_HOME
REAL_HOME="$(ls -d /opt/oracle/product/*/dbhome_* 2>/dev/null | head -n 1 || true)"
if [[ -z "$REAL_HOME" || ! -x "$REAL_HOME/bin/sqlplus" ]]; then
  echo "[$(ts)] ERROR: No se encontró ORACLE_HOME válido en /opt/oracle/product/." >&2
  exit 1
fi
echo "[$(ts)] ORACLE_HOME detectado: $REAL_HOME"

# Actualizar env.sh con la ruta real si difiere
if [[ -f /home/oracle/env.sh ]]; then
  sed -i "s|^export ORACLE_HOME=.*|export ORACLE_HOME=\"${REAL_HOME}\"|" /home/oracle/env.sh
  chown oracle:oinstall /home/oracle/env.sh
  chmod 600 /home/oracle/env.sh
fi

# Configurar listener básico con netca como oracle (idempotente) para tener lsnrctl OK en ambos nodos
su - oracle -c "source /home/oracle/env.sh && if [[ ! -f \$ORACLE_HOME/network/admin/listener.ora ]]; then netca -silent -responseFile \$ORACLE_HOME/assistants/netca/netca.rsp; else lsnrctl status >/dev/null 2>&1 || lsnrctl start; fi"

{
  echo "[$(ts)] === Verificación software en $(hostname -s) ==="
  rpm -q oracle-database-preinstall-19c oracle-database-ee-19c
  ls -ld /opt/oracle "$REAL_HOME"
  su - oracle -c "source /home/oracle/env.sh && sqlplus -V && lsnrctl status"
} | tee -a /home/oracle/evidencias/faseB_sw.log
chown oracle:oinstall /home/oracle/evidencias/faseB_sw.log

echo "[$(ts)] Instalación de software completada en $(hostname -s)."
