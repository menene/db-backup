#!/bin/bash
# =============================================================================
#  cloud/upload_gdrive.sh
#  Sube archivos de respaldo a Google Drive (o cualquier remoto compatible con rclone)
#  usando rclone. rclone soporta más de 70 proveedores: Google Drive, S3,
#  Dropbox, OneDrive, Backblaze B2, SFTP, y más.
#
#  Configuración inicial (una sola vez):
#    1. Instalar rclone:      curl https://rclone.org/install.sh | sudo bash
#    2. Configurar remoto:    rclone config
#       → Elegir "n" para nuevo remoto
#       → Asignarle un nombre (ej. "gdrive")
#       → Elegir "drive" para Google Drive
#       → Seguir el flujo OAuth en el navegador
#    3. Probarlo:             rclone ls gdrive:
#
#  Uso:
#    ./cloud/upload_gdrive.sh [directorio_local]
#
#  Ejemplos:
#    ./cloud/upload_gdrive.sh
#    ./cloud/upload_gdrive.sh /var/backups/mysql
# =============================================================================

set -euo pipefail

# --------------------------------------------------------------------------- #
#  Cargar variables de entorno
# --------------------------------------------------------------------------- #
ENV_FILE="$(dirname "$0")/../.env"
if [[ ! -f "$ENV_FILE" ]]; then
    echo "[ERROR] Archivo .env no encontrado: $ENV_FILE"
    exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

RCLONE_REMOTE="${RCLONE_REMOTE:?RCLONE_REMOTE es requerido (ej. gdrive)}"
RCLONE_BACKUP_FOLDER="${RCLONE_BACKUP_FOLDER:-db-backups}"

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[rclone Upload][$TIMESTAMP]"

# --------------------------------------------------------------------------- #
#  Verificar que rclone esté instalado
# --------------------------------------------------------------------------- #
if ! command -v rclone &> /dev/null; then
    echo "[ERROR] rclone no está instalado."
    echo "        Instálalo con: curl https://rclone.org/install.sh | sudo bash"
    exit 1
fi

# --------------------------------------------------------------------------- #
#  Determinar fuentes locales
# --------------------------------------------------------------------------- #
if [[ -n "${1:-}" ]]; then
    SOURCES=("$1")
else
    SOURCES=(
        "${MYSQL_BACKUP_DIR:-/var/backups/mysql}"
        "${PG_BACKUP_DIR:-/var/backups/postgresql}"
    )
fi

# --------------------------------------------------------------------------- #
#  Subir cada directorio fuente
# --------------------------------------------------------------------------- #
for SRC in "${SOURCES[@]}"; do
    if [[ ! -d "$SRC" ]]; then
        echo "$LOG_PREFIX [AVISO] Directorio no encontrado, omitiendo: $SRC"
        continue
    fi

    # Ruta destino dentro del almacenamiento en la nube
    # ej. gdrive:db-backups/mysql/
    DEST_NAME=$(basename "$SRC")
    REMOTE_DEST="${RCLONE_REMOTE}:${RCLONE_BACKUP_FOLDER}/${DEST_NAME}"

    echo "$LOG_PREFIX Subiendo: $SRC → $REMOTE_DEST"

    rclone copy \
        "$SRC/" \
        "$REMOTE_DEST" \
        --progress \                    # Mostrar progreso de transferencia
        --transfers=4 \                 # Transferencias de archivos en paralelo
        --checkers=8 \                  # Verificadores de archivos en paralelo
        --retries=3 \                   # Reintentar transferencias fallidas
        --low-level-retries=10 \
        --stats=30s \                   # Imprimir estadísticas cada 30 segundos
        --log-level=INFO

    echo "$LOG_PREFIX ✓ Subido: $SRC → $REMOTE_DEST"
done

echo "$LOG_PREFIX ✅ Todas las subidas completadas."

# --------------------------------------------------------------------------- #
#  NOTAS PARA ESTUDIANTES
# --------------------------------------------------------------------------- #
#
#  Comandos útiles de rclone:
#
#    rclone ls gdrive:db-backups/         # Listar archivos en la nube
#    rclone lsd gdrive:                   # Listar directorios
#    rclone size gdrive:db-backups/       # Ver tamaño total del remoto
#    rclone check /directorio/local gdrive:ruta  # Verificar integridad de archivos subidos
#    rclone delete gdrive:db-backups/old  # Eliminar archivos remotos
#
#  Para usar con otros proveedores, se debe cambiar RCLONE_REMOTE en .env:
#    - "s3bucket"  → Amazon S3
#    - "onedrive"  → Microsoft OneDrive
#    - "dropbox"   → Dropbox
#    - "b2bucket"  → Backblaze B2
#
#  rclone copy vs rclone sync:
#    copy  → Copia archivos del origen al destino. NO elimina nada en el destino.
#    sync  → Hace el destino idéntico al origen. ELIMINA archivos que no están en el origen.
#    Usar "copy" para respaldos. "sync" es demasiado destructivo.
