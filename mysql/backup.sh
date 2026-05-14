#!/bin/bash
# =============================================================================
#  mysql/backup.sh
#  Respalda una o todas las bases de datos MySQL usando mysqldump.
#  Genera un archivo .sql.gz comprimido con marca de tiempo en el nombre.
#
#  Uso:
#    ./mysql/backup.sh              # usa .env en la raíz del repo
#    ./mysql/backup.sh /ruta/.env   # archivo env personalizado
# =============================================================================

set -euo pipefail  # Salir en error, variables no definidas, fallos en pipes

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
#  Configuración (con valores por defecto)
# --------------------------------------------------------------------------- #
MYSQL_HOST="${MYSQL_HOST:-localhost}"
MYSQL_PORT="${MYSQL_PORT:-3306}"
MYSQL_USER="${MYSQL_USER:?MYSQL_USER es requerido}"
MYSQL_PASSWORD="${MYSQL_PASSWORD:?MYSQL_PASSWORD es requerido}"
BACKUP_DIR="${MYSQL_BACKUP_DIR:-/var/backups/mysql}"
RETENTION_DAYS="${MYSQL_RETENTION_DAYS:-7}"

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[MySQL Backup][$TIMESTAMP]"

# --------------------------------------------------------------------------- #
#  Crear directorio de respaldo si no existe
# --------------------------------------------------------------------------- #
mkdir -p "$BACKUP_DIR"

# --------------------------------------------------------------------------- #
#  Escribir archivo temporal de credenciales MySQL (evita contraseña en la
#  lista de procesos). Es más seguro que pasar -p en la línea de comandos.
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

# Asegurar que el archivo de credenciales se elimine al salir (incluso en error)
trap 'rm -f "$MYSQL_CREDS_FILE"' EXIT

# --------------------------------------------------------------------------- #
#  Función de respaldo para una sola base de datos
# --------------------------------------------------------------------------- #
backup_database() {
    local db_name="$1"
    local filename="${BACKUP_DIR}/${db_name}_${TIMESTAMP}.sql.gz"

    echo "$LOG_PREFIX Respaldando base de datos: $db_name"

    mysqldump \
        --defaults-extra-file="$MYSQL_CREDS_FILE" \
        --single-transaction \    # Snapshot consistente sin bloqueos (InnoDB)
        --routines \              # Incluir procedimientos almacenados y funciones
        --triggers \              # Incluir triggers
        --events \                # Incluir eventos programados
        --hex-blob \              # Exportar campos BLOB en hex (más seguro)
        --set-gtid-purged=OFF \   # Evitar problemas con GTID al restaurar en otro servidor
        "$db_name" \
        | gzip -9 > "$filename"

    local size
    size=$(du -sh "$filename" | cut -f1)
    echo "$LOG_PREFIX ✓ Guardado: $filename ($size)"
}

# --------------------------------------------------------------------------- #
#  Respaldar todas las bases de datos O una específica
# --------------------------------------------------------------------------- #
if [[ -z "${MYSQL_DATABASE:-}" ]]; then
    # No se especificó BD — respaldar TODAS (excepto esquemas del sistema)
    echo "$LOG_PREFIX No se especificó base de datos. Respaldando TODAS las bases de datos de usuario..."

    databases=$(mysql \
        --defaults-extra-file="$MYSQL_CREDS_FILE" \
        --skip-column-names \
        -e "SHOW DATABASES WHERE \`Database\` NOT IN ('information_schema','performance_schema','mysql','sys');")

    if [[ -z "$databases" ]]; then
        echo "$LOG_PREFIX [AVISO] No se encontraron bases de datos de usuario."
        exit 0
    fi

    while IFS= read -r db; do
        backup_database "$db"
    done <<< "$databases"

else
    # Respaldar una base de datos específica
    backup_database "$MYSQL_DATABASE"
fi

# --------------------------------------------------------------------------- #
#  Rotar respaldos antiguos (eliminar archivos más viejos que RETENTION_DAYS)
# --------------------------------------------------------------------------- #
echo "$LOG_PREFIX Eliminando respaldos más antiguos de ${RETENTION_DAYS} días..."
find "$BACKUP_DIR" -name "*.sql.gz" -mtime +"$RETENTION_DAYS" -delete
echo "$LOG_PREFIX ✓ Rotación completada."

echo "$LOG_PREFIX ✅ Respaldo finalizado correctamente."
