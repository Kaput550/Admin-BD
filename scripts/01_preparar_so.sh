#!/usr/bin/env bash
# 01_preparar_so.sh - Preparación de SO para Oracle 19c EE (ejecutar como root en ambos nodos)
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

if [[ "$(id -u)" -ne 0 ]]; then
  echo "[$(ts)] ERROR: Este script debe ejecutarse como root." >&2
  exit 1
fi

echo "[$(ts)] Iniciando preparación del SO en $(hostname -s)..."

# Instalar paquete de prerrequisitos Oracle 19c (idempotente)
if rpm -q oracle-database-preinstall-19c >/dev/null 2>&1; then
  echo "[$(ts)] oracle-database-preinstall-19c ya está instalado."
else
  echo "[$(ts)] Instalando oracle-database-preinstall-19c..."
  dnf install -y oracle-database-preinstall-19c
fi

# Poner SELinux en modo permissive (en caliente y persistente)
if command -v getenforce >/dev/null 2>&1 && [[ "$(getenforce)" == "Enforcing" ]]; then
  setenforce 0
fi
if [[ -f /etc/selinux/config ]]; then
  sed -i 's/^SELINUX=.*/SELINUX=permissive/' /etc/selinux/config
fi

# Verificar/completar entradas en /etc/hosts
grep -qE '^10\.0\.0\.10[[:space:]]+nodo1' /etc/hosts || echo "10.0.0.10 nodo1" >> /etc/hosts
grep -qE '^10\.0\.0\.11[[:space:]]+nodo2' /etc/hosts || echo "10.0.0.11 nodo2" >> /etc/hosts

# Crear directorios requeridos por el spec
mkdir -p /opt/oracle /u02/oradata /u02/fra /u02/backup /u02/aux /home/oracle/evidencias /home/oracle/scripts
chown oracle:oinstall /opt/oracle /u02 /u02/oradata /u02/fra /u02/backup /u02/aux
chmod 775 /opt/oracle /u02 /u02/oradata /u02/fra /u02/backup /u02/aux
chown -R oracle:oinstall /home/oracle/evidencias /home/oracle/scripts

# Instalar env.sh para el usuario oracle si fue copiado a /home/opc/env.sh
if [[ -f /home/opc/env.sh ]] && { [[ ! -f /home/oracle/env.sh ]] || [[ /home/opc/env.sh -nt /home/oracle/env.sh ]]; }; then
  cp /home/opc/env.sh /home/oracle/env.sh
  chown oracle:oinstall /home/oracle/env.sh
  chmod 600 /home/oracle/env.sh
fi

# Cargar env.sh automáticamente en sesiones login de oracle
touch /home/oracle/.bash_profile
chown oracle:oinstall /home/oracle/.bash_profile
if ! grep -q '/home/oracle/env.sh' /home/oracle/.bash_profile; then
  echo '[ -f /home/oracle/env.sh ] && source /home/oracle/env.sh' >> /home/oracle/.bash_profile
fi

# Registrar salida en /home/oracle/evidencias/faseB_so.log
{
  echo "[$(ts)] === Verificación SO en $(hostname -s) ==="
  id oracle
  getenforce
  ls -ld /opt/oracle /u02 /u02/oradata /u02/fra /u02/backup /u02/aux /home/oracle/evidencias
  cat /etc/hosts
} | tee -a /home/oracle/evidencias/faseB_so.log
chown oracle:oinstall /home/oracle/evidencias/faseB_so.log

echo "[$(ts)] Preparación de SO completada en $(hostname -s)."
