#!/bin/bash
# =============================================================================
#  mysql/restore.sh
#  Restaura una base de datos MySQL desde un archivo de respaldo .sql o .sql.gz.
#
#  Uso:
#    ./mysql/restore.sh <archivo_respaldo> [base_de_datos_destino]
#
#  Ejemplos:
#    ./mysql/restore.sh /var/backups/mysql/mydb_20240101_020000.sql.gz
#    ./mysql/restore.sh /var/backups/mysql/mydb_20240101_020000.sql.gz nueva_bd
# =============================================================================

set -euo pipefail

# --------------------------------------------------------------------------- #
#  Argumentos
# --------------------------------------------------------------------------- #
BACKUP_FILE="${1:-}"
TARGET_DB="${2:-}"

if [[ -z "$BACKUP_FILE" ]]; then
    echo "Uso: $0 <archivo_respaldo> [base_de_datos_destino]"
    echo ""
    echo "  archivo_respaldo         Ruta al archivo de respaldo .sql o .sql.gz"
    echo "  base_de_datos_destino    (opcional) Nombre de la BD donde restaurar."
    echo "                           Si se omite, se usa el nombre original."
    exit 1
fi

if [[ ! -f "$BACKUP_FILE" ]]; then
    echo "[ERROR] Archivo de respaldo no encontrado: $BACKUP_FILE"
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

MYSQL_HOST="${MYSQL_HOST:-localhost}"
MYSQL_PORT="${MYSQL_PORT:-3306}"
MYSQL_USER="${MYSQL_USER:?MYSQL_USER es requerido}"
MYSQL_PASSWORD="${MYSQL_PASSWORD:?MYSQL_PASSWORD es requerido}"

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[MySQL Restore][$TIMESTAMP]"

# --------------------------------------------------------------------------- #
#  Determinar nombre de la base de datos destino
# --------------------------------------------------------------------------- #
if [[ -z "$TARGET_DB" ]]; then
    # Intentar inferir desde el nombre del archivo: mydb_20240101_020000.sql.gz → mydb
    FILENAME=$(basename "$BACKUP_FILE")
    TARGET_DB="${FILENAME%%_[0-9]*}"  # Eliminar sufijo de marca de tiempo
    echo "$LOG_PREFIX Base de datos destino inferida: '$TARGET_DB'"
fi

# --------------------------------------------------------------------------- #
#  Archivo de credenciales
# --------------------------------------------------------------------------- #
MYSQL_CREDS_FILE=$(mktemp)
chmod 600 "$MYSQL_CREDS_FILE"

cat > "$MYSQL_CREDS_FILE" <<EOF
[client]
host=${MYSQL_HOST}
port=${MYSQL_PORT}
user=${MYSQL_USER}
password=${MYSQL_PASSWORD}
EOF

trap 'rm -f "$MYSQL_CREDS_FILE"' EXIT

# --------------------------------------------------------------------------- #
#  Confirmación de seguridad
# --------------------------------------------------------------------------- #
echo ""
echo "⚠️  ADVERTENCIA: Esto sobreescribirá la base de datos '$TARGET_DB' en $MYSQL_HOST."
echo "   Archivo de respaldo: $BACKUP_FILE"
echo ""
read -rp "Ingrese el nombre de la base de datos para confirmar: " CONFIRM

if [[ "$CONFIRM" != "$TARGET_DB" ]]; then
    echo "[CANCELADO] La confirmación no coincide. No se realizaron cambios."
    exit 1
fi

# --------------------------------------------------------------------------- #
#  Crear la base de datos si no existe
# --------------------------------------------------------------------------- #
echo "$LOG_PREFIX Creando base de datos '$TARGET_DB' si no existe..."
mysql \
    --defaults-extra-file="$MYSQL_CREDS_FILE" \
    -e "CREATE DATABASE IF NOT EXISTS \`${TARGET_DB}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"

# --------------------------------------------------------------------------- #
#  Restaurar
# --------------------------------------------------------------------------- #
echo "$LOG_PREFIX Restaurando desde: $BACKUP_FILE"

if [[ "$BACKUP_FILE" == *.gz ]]; then
    # Respaldo comprimido
    gunzip -c "$BACKUP_FILE" | mysql \
        --defaults-extra-file="$MYSQL_CREDS_FILE" \
        "$TARGET_DB"
else
    # SQL plano
    mysql \
        --defaults-extra-file="$MYSQL_CREDS_FILE" \
        "$TARGET_DB" < "$BACKUP_FILE"
fi

echo "$LOG_PREFIX ✅ Restauración completada correctamente en la base de datos: '$TARGET_DB'"
