#!/bin/bash
# =============================================================================
#  transfer/send_rsync.sh
#  Envía un directorio local de respaldos a un servidor remoto usando rsync sobre SSH.
#
#  rsync es preferible sobre scp para transferencias grandes o recurrentes porque:
#    - Solo envía los archivos que HAN CAMBIADO (sincronización delta)
#    - Soporta reanudar transferencias interrumpidas
#    - Puede eliminar archivos en el remoto que fueron eliminados localmente (--delete)
#    - Muestra progreso y estadísticas de transferencia
#
#  Requisitos previos:
#    - Autenticación por clave SSH configurada (sin solicitudes de contraseña)
#    - rsync instalado en local y remoto: apt install rsync
#
#  Uso:
#    ./transfer/send_rsync.sh [directorio_local] [archivo_env]
#
#  Ejemplos:
#    ./transfer/send_rsync.sh /var/backups/mysql
#    ./transfer/send_rsync.sh /var/backups/postgresql /custom/.env
# =============================================================================

set -euo pipefail

# --------------------------------------------------------------------------- #
#  Argumentos
# --------------------------------------------------------------------------- #
LOCAL_DIR="${1:-}"
ENV_FILE="${2:-$(dirname "$0")/../.env}"

# --------------------------------------------------------------------------- #
#  Cargar variables de entorno
# --------------------------------------------------------------------------- #
if [[ ! -f "$ENV_FILE" ]]; then
    echo "[ERROR] Archivo .env no encontrado: $ENV_FILE"
    exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

REMOTE_USER="${REMOTE_USER:?REMOTE_USER es requerido}"
REMOTE_HOST="${REMOTE_HOST:?REMOTE_HOST es requerido}"
REMOTE_PORT="${REMOTE_PORT:-22}"
REMOTE_BACKUP_DIR="${REMOTE_BACKUP_DIR:?REMOTE_BACKUP_DIR es requerido}"
SSH_KEY_PATH="${SSH_KEY_PATH:-~/.ssh/id_rsa}"

# Si no se indicó directorio local, usar los de MySQL y PostgreSQL
if [[ -z "$LOCAL_DIR" ]]; then
    SOURCES=("${MYSQL_BACKUP_DIR:-/var/backups/mysql}" "${PG_BACKUP_DIR:-/var/backups/postgresql}")
else
    SOURCES=("$LOCAL_DIR")
fi

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[rsync Transfer][$TIMESTAMP]"

# --------------------------------------------------------------------------- #
#  Transferir cada directorio fuente
# --------------------------------------------------------------------------- #
for SRC in "${SOURCES[@]}"; do
    if [[ ! -d "$SRC" ]]; then
        echo "$LOG_PREFIX [AVISO] Directorio no encontrado, omitiendo: $SRC"
        continue
    fi

    echo "$LOG_PREFIX Transfiriendo: $SRC → ${REMOTE_USER}@${REMOTE_HOST}:${REMOTE_BACKUP_DIR}"

    rsync \
        --archive \                          # Preservar permisos, marcas de tiempo, symlinks
        --compress \                         # Comprimir datos durante la transferencia
        --progress \                         # Mostrar progreso por archivo
        --stats \                            # Mostrar resumen de transferencia al final
        --delete \                           # Eliminar en remoto los archivos que ya no existen localmente
        --human-readable \
        --rsh="ssh -p ${REMOTE_PORT} -i ${SSH_KEY_PATH} -o StrictHostKeyChecking=no" \
        "$SRC/" \
        "${REMOTE_USER}@${REMOTE_HOST}:${REMOTE_BACKUP_DIR}/$(basename "$SRC")/"

    echo "$LOG_PREFIX ✓ Transferencia completada para: $SRC"
done

echo "$LOG_PREFIX ✅ Todas las transferencias completadas."

# --------------------------------------------------------------------------- #
#  NOTAS PARA ESTUDIANTES
# --------------------------------------------------------------------------- #
# 1. Es necesario configurar autenticación por clave SSH antes de usar este script:
#
#      ssh-keygen -t ed25519 -C "backup@miservidor"
#      ssh-copy-id -i ~/.ssh/id_ed25519.pub usuario@servidor-remoto
#
# 2. Se recomienda probar la conectividad manualmente primero:
#
#      ssh -p 22 -i ~/.ssh/id_rsa usuario@servidor-remoto "echo OK"
#
# 3. Modo simulación (muestra qué se transferiría sin ejecutar la transferencia):
#
#      rsync --dry-run --archive --verbose /directorio/local/ usuario@host:/directorio/remoto/
#
# 4. Para mantener el remoto como espejo (eliminar respaldos locales antiguos):
#    --delete ya está incluido. Se puede eliminar si se prefiere un archivo acumulativo.
