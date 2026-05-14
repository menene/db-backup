#!/bin/bash
# =============================================================================
#  postgresql/restore.sh
#  Restaura una base de datos PostgreSQL desde un archivo de respaldo .sql o .sql.gz.
#
#  Uso:
#    ./postgresql/restore.sh <archivo_respaldo> [base_de_datos_destino]
#
#  Ejemplos:
#    ./postgresql/restore.sh /var/backups/postgresql/mydb_20240101_020000.sql.gz
#    ./postgresql/restore.sh /var/backups/postgresql/mydb_20240101_020000.sql.gz nueva_bd
# =============================================================================

set -euo pipefail

# --------------------------------------------------------------------------- #
#  Argumentos
# --------------------------------------------------------------------------- #
BACKUP_FILE="${1:-}"
TARGET_DB="${2:-}"

if [[ -z "$BACKUP_FILE" ]]; then
    echo "Uso: $0 <archivo_respaldo> [base_de_datos_destino]"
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

PG_HOST="${PG_HOST:-localhost}"
PG_PORT="${PG_PORT:-5432}"
PG_USER="${PG_USER:?PG_USER es requerido}"
PG_PASSWORD="${PG_PASSWORD:?PG_PASSWORD es requerido}"

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[PG Restore][$TIMESTAMP]"

# --------------------------------------------------------------------------- #
#  Determinar nombre de la base de datos destino
# --------------------------------------------------------------------------- #
if [[ -z "$TARGET_DB" ]]; then
    FILENAME=$(basename "$BACKUP_FILE")
    TARGET_DB="${FILENAME%%_[0-9]*}"
    echo "$LOG_PREFIX Base de datos destino inferida: '$TARGET_DB'"
fi

# --------------------------------------------------------------------------- #
#  Configurar autenticación con .pgpass
# --------------------------------------------------------------------------- #
PGPASS_FILE=$(mktemp)
chmod 600 "$PGPASS_FILE"
echo "${PG_HOST}:${PG_PORT}:*:${PG_USER}:${PG_PASSWORD}" > "$PGPASS_FILE"
export PGPASSFILE="$PGPASS_FILE"

trap 'rm -f "$PGPASS_FILE"' EXIT

# --------------------------------------------------------------------------- #
#  Confirmación de seguridad
# --------------------------------------------------------------------------- #
echo ""
echo "⚠️  ADVERTENCIA: Esto ELIMINARÁ y recreará la base de datos '$TARGET_DB' en $PG_HOST."
echo "   Archivo de respaldo: $BACKUP_FILE"
echo ""
read -rp "Ingrese el nombre de la base de datos para confirmar: " CONFIRM

if [[ "$CONFIRM" != "$TARGET_DB" ]]; then
    echo "[CANCELADO] La confirmación no coincide. No se realizaron cambios."
    exit 1
fi

# --------------------------------------------------------------------------- #
#  Eliminar y recrear la base de datos destino
# --------------------------------------------------------------------------- #
echo "$LOG_PREFIX Eliminando base de datos '$TARGET_DB' si existe..."
psql \
    --host="$PG_HOST" \
    --port="$PG_PORT" \
    --username="$PG_USER" \
    -d postgres \
    -c "DROP DATABASE IF EXISTS \"${TARGET_DB}\";"

echo "$LOG_PREFIX Creando base de datos '$TARGET_DB'..."
psql \
    --host="$PG_HOST" \
    --port="$PG_PORT" \
    --username="$PG_USER" \
    -d postgres \
    -c "CREATE DATABASE \"${TARGET_DB}\" ENCODING 'UTF8';"

# --------------------------------------------------------------------------- #
#  Restaurar
# --------------------------------------------------------------------------- #
echo "$LOG_PREFIX Restaurando desde: $BACKUP_FILE"

if [[ "$BACKUP_FILE" == *.gz ]]; then
    gunzip -c "$BACKUP_FILE" | psql \
        --host="$PG_HOST" \
        --port="$PG_PORT" \
        --username="$PG_USER" \
        --dbname="$TARGET_DB"
else
    psql \
        --host="$PG_HOST" \
        --port="$PG_PORT" \
        --username="$PG_USER" \
        --dbname="$TARGET_DB" \
        < "$BACKUP_FILE"
fi

echo "$LOG_PREFIX ✅ Restauración completada correctamente en la base de datos: '$TARGET_DB'"
