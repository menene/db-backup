#!/bin/bash
# =============================================================================
#  postgresql/backup.sh
#  Respalda una o todas las bases de datos PostgreSQL usando pg_dump / pg_dumpall.
#  Genera un archivo .sql.gz comprimido con marca de tiempo en el nombre.
#
#  Uso:
#    ./postgresql/backup.sh              # usa .env en la raíz del repo
#    ./postgresql/backup.sh /ruta/.env   # archivo env personalizado
# =============================================================================

set -euo pipefail

# --------------------------------------------------------------------------- #
#  Cargar variables de entorno
# --------------------------------------------------------------------------- #
ENV_FILE="${1:-$(dirname "$0")/../.env}"

if [[ ! -f "$ENV_FILE" ]]; then
    echo "[ERROR] Archivo .env no encontrado en: $ENV_FILE"
    echo "        Copia .env.example a .env y completa tus credenciales."
    exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

# --------------------------------------------------------------------------- #
#  Configuración
# --------------------------------------------------------------------------- #
PG_HOST="${PG_HOST:-localhost}"
PG_PORT="${PG_PORT:-5432}"
PG_USER="${PG_USER:?PG_USER es requerido}"
PG_PASSWORD="${PG_PASSWORD:?PG_PASSWORD es requerido}"
BACKUP_DIR="${PG_BACKUP_DIR:-/var/backups/postgresql}"
RETENTION_DAYS="${PG_RETENTION_DAYS:-7}"

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[PG Backup][$TIMESTAMP]"

# --------------------------------------------------------------------------- #
#  Crear directorio de respaldo
# --------------------------------------------------------------------------- #
mkdir -p "$BACKUP_DIR"

# --------------------------------------------------------------------------- #
#  PostgreSQL usa un archivo .pgpass para autenticación no interactiva.
#  Formato: hostname:puerto:base_de_datos:usuario:contraseña
# --------------------------------------------------------------------------- #
PGPASS_FILE=$(mktemp)
chmod 600 "$PGPASS_FILE"
echo "${PG_HOST}:${PG_PORT}:*:${PG_USER}:${PG_PASSWORD}" > "$PGPASS_FILE"
export PGPASSFILE="$PGPASS_FILE"

trap 'rm -f "$PGPASS_FILE"' EXIT

# --------------------------------------------------------------------------- #
#  Función de respaldo para una sola base de datos
# --------------------------------------------------------------------------- #
backup_database() {
    local db_name="$1"
    local filename="${BACKUP_DIR}/${db_name}_${TIMESTAMP}.sql.gz"

    echo "$LOG_PREFIX Respaldando base de datos: $db_name"

    pg_dump \
        --host="$PG_HOST" \
        --port="$PG_PORT" \
        --username="$PG_USER" \
        --format=plain \          # SQL plano (compatible, fácil de inspeccionar)
        --no-owner \              # No incluir comandos de propiedad
        --no-acl \                # No incluir comandos de privilegios
        --verbose \
        "$db_name" \
        | gzip -9 > "$filename"

    local size
    size=$(du -sh "$filename" | cut -f1)
    echo "$LOG_PREFIX ✓ Guardado: $filename ($size)"
}

# --------------------------------------------------------------------------- #
#  Respaldar todas las bases de datos O una específica
# --------------------------------------------------------------------------- #
if [[ -z "${PG_DATABASE:-}" ]]; then
    # No se especificó BD — respaldar TODAS las de usuario (excluir las del sistema)
    echo "$LOG_PREFIX No se especificó base de datos. Respaldando TODAS las bases de datos de usuario..."

    databases=$(psql \
        --host="$PG_HOST" \
        --port="$PG_PORT" \
        --username="$PG_USER" \
        --tuples-only \
        --no-align \
        -c "SELECT datname FROM pg_database
            WHERE datistemplate = false
              AND datname NOT IN ('postgres')
            ORDER BY datname;")

    if [[ -z "$databases" ]]; then
        echo "$LOG_PREFIX [AVISO] No se encontraron bases de datos de usuario."
        exit 0
    fi

    while IFS= read -r db; do
        [[ -z "$db" ]] && continue
        backup_database "$db"
    done <<< "$databases"

    # También exportar objetos globales (roles, tablespaces) — útil solo para respaldo completo del clúster
    GLOBALS_FILE="${BACKUP_DIR}/globals_${TIMESTAMP}.sql.gz"
    echo "$LOG_PREFIX Respaldando objetos globales (roles, tablespaces)..."
    pg_dumpall \
        --host="$PG_HOST" \
        --port="$PG_PORT" \
        --username="$PG_USER" \
        --globals-only \
        | gzip -9 > "$GLOBALS_FILE"
    echo "$LOG_PREFIX ✓ Globals guardados: $GLOBALS_FILE"

else
    backup_database "$PG_DATABASE"
fi

# --------------------------------------------------------------------------- #
#  Rotar respaldos antiguos
# --------------------------------------------------------------------------- #
echo "$LOG_PREFIX Eliminando respaldos más antiguos de ${RETENTION_DAYS} días..."
find "$BACKUP_DIR" -name "*.sql.gz" -mtime +"$RETENTION_DAYS" -delete
echo "$LOG_PREFIX ✓ Rotación completada."

echo "$LOG_PREFIX ✅ Respaldo finalizado correctamente."
