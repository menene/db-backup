#!/bin/bash
# =============================================================================
#  transfer/send_scp.sh
#  Envía un archivo (o directorio) de respaldo a un servidor remoto usando scp.
#
#  Cuándo usar scp vs rsync:
#    - Usa scp para transferencias simples y puntuales de un solo archivo
#    - Usa rsync para sincronizaciones recurrentes de directorios completos (es más inteligente)
#
#  Requisitos previos:
#    - Autenticación por clave SSH configurada
#
#  Uso:
#    ./transfer/send_scp.sh <archivo_o_directorio>
#
#  Ejemplos:
#    ./transfer/send_scp.sh /var/backups/mysql/mydb_20240101_020000.sql.gz
#    ./transfer/send_scp.sh /var/backups/mysql   # transfiere el directorio completo
# =============================================================================

set -euo pipefail

# --------------------------------------------------------------------------- #
#  Argumentos
# --------------------------------------------------------------------------- #
SOURCE_PATH="${1:-}"

if [[ -z "$SOURCE_PATH" ]]; then
    echo "Uso: $0 <archivo_o_directorio>"
    exit 1
fi

if [[ ! -e "$SOURCE_PATH" ]]; then
    echo "[ERROR] Fuente no encontrada: $SOURCE_PATH"
    exit 1
fi

# --------------------------------------------------------------------------- #
#  Cargar variables de entorno
# --------------------------------------------------------------------------- #
ENV_FILE="$(dirname "$0")/../.env"
if [[ -f "$ENV_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$ENV_FILE"
fi

REMOTE_USER="${REMOTE_USER:?REMOTE_USER es requerido}"
REMOTE_HOST="${REMOTE_HOST:?REMOTE_HOST es requerido}"
REMOTE_PORT="${REMOTE_PORT:-22}"
REMOTE_BACKUP_DIR="${REMOTE_BACKUP_DIR:?REMOTE_BACKUP_DIR es requerido}"
SSH_KEY_PATH="${SSH_KEY_PATH:-~/.ssh/id_rsa}"

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[scp Transfer][$TIMESTAMP]"

# --------------------------------------------------------------------------- #
#  Construir comando scp
#  -r  : recursivo (necesario si SOURCE_PATH es un directorio)
#  -P  : puerto (nota: scp usa -P, no -p)
#  -i  : archivo de identidad (clave privada)
# --------------------------------------------------------------------------- #
SCP_FLAGS="-P ${REMOTE_PORT} -i ${SSH_KEY_PATH}"

if [[ -d "$SOURCE_PATH" ]]; then
    SCP_FLAGS="$SCP_FLAGS -r"  # Agregar flag recursivo para directorios
fi

DESTINATION="${REMOTE_USER}@${REMOTE_HOST}:${REMOTE_BACKUP_DIR}/"

echo "$LOG_PREFIX Enviando: $SOURCE_PATH"
echo "$LOG_PREFIX     Hacia: $DESTINATION"

# shellcheck disable=SC2086
scp $SCP_FLAGS "$SOURCE_PATH" "$DESTINATION"

echo "$LOG_PREFIX ✅ Transferencia completada."
