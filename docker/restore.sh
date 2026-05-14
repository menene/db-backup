#!/bin/bash
# =============================================================================
#  docker/restore.sh
#  Restaura una base de datos MySQL o PostgreSQL dentro de un contenedor Docker
#  a partir de un archivo de respaldo .sql o .sql.gz en el host.
#
#  El archivo se descomprime en el host y se envía al contenedor vía
#  docker exec con entrada estándar (-i).
#
#  Uso:
#    ./docker/restore.sh <archivo_respaldo> [base_de_datos_destino]
#
#  Ejemplos:
#    ./docker/restore.sh /var/backups/mysql/mydb_20240101_020000.sql.gz
#    ./docker/restore.sh /var/backups/postgresql/mydb_20240101_020000.sql.gz nueva_bd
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
    echo "  archivo_respaldo         Ruta al archivo .sql o .sql.gz en el host"
    echo "  base_de_datos_destino    (opcional) Nombre de la BD destino"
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

DOCKER_DB_TYPE="${DOCKER_DB_TYPE:?DOCKER_DB_TYPE es requerido (mysql o postgresql)}"
DOCKER_CONTAINER="${DOCKER_CONTAINER:?DOCKER_CONTAINER es requerido}"

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[Docker Restore][$TIMESTAMP]"

# --------------------------------------------------------------------------- #
#  Verificar Docker y contenedor
# --------------------------------------------------------------------------- #
if ! command -v docker &> /dev/null; then
    echo "[ERROR] Docker no está instalado o no se encuentra en el PATH."
    exit 1
fi

if ! docker inspect --format='{{.State.Running}}' "$DOCKER_CONTAINER" 2>/dev/null | grep -q "true"; then
    echo "[ERROR] El contenedor '$DOCKER_CONTAINER' no está en ejecución."
    echo "        Verificar con: docker ps"
    exit 1
fi

# --------------------------------------------------------------------------- #
#  Inferir nombre de base de datos destino
# --------------------------------------------------------------------------- #
if [[ -z "$TARGET_DB" ]]; then
    FILENAME=$(basename "$BACKUP_FILE")
    TARGET_DB="${FILENAME%%_[0-9]*}"
    echo "$LOG_PREFIX Base de datos destino inferida: '$TARGET_DB'"
fi

# --------------------------------------------------------------------------- #
#  Confirmación de seguridad
# --------------------------------------------------------------------------- #
echo ""
echo "⚠️  ADVERTENCIA: Se sobreescribirá la base de datos '$TARGET_DB'"
echo "   en el contenedor '$DOCKER_CONTAINER'."
echo "   Archivo de respaldo: $BACKUP_FILE"
echo ""
read -rp "Ingrese el nombre de la base de datos para confirmar: " CONFIRM

if [[ "$CONFIRM" != "$TARGET_DB" ]]; then
    echo "[CANCELADO] La confirmación no coincide. No se realizaron cambios."
    exit 1
fi

# --------------------------------------------------------------------------- #
#  Función de restauración MySQL en Docker
# --------------------------------------------------------------------------- #
restore_mysql_docker() {
    echo "$LOG_PREFIX Creando base de datos '$TARGET_DB' si no existe..."
    docker exec "$DOCKER_CONTAINER" \
        mysql \
            --user="${MYSQL_USER:?MYSQL_USER es requerido}" \
            --password="${MYSQL_PASSWORD:?MYSQL_PASSWORD es requerido}" \
            -e "CREATE DATABASE IF NOT EXISTS \`${TARGET_DB}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"

    echo "$LOG_PREFIX Restaurando desde: $BACKUP_FILE"

    if [[ "$BACKUP_FILE" == *.gz ]]; then
        gunzip -c "$BACKUP_FILE" | docker exec -i "$DOCKER_CONTAINER" \
            mysql \
                --user="${MYSQL_USER}" \
                --password="${MYSQL_PASSWORD}" \
                "$TARGET_DB"
    else
        docker exec -i "$DOCKER_CONTAINER" \
            mysql \
                --user="${MYSQL_USER}" \
                --password="${MYSQL_PASSWORD}" \
                "$TARGET_DB" < "$BACKUP_FILE"
    fi
}

# --------------------------------------------------------------------------- #
#  Función de restauración PostgreSQL en Docker
# --------------------------------------------------------------------------- #
restore_pg_docker() {
    echo "$LOG_PREFIX Eliminando base de datos '$TARGET_DB' si existe..."
    docker exec \
        -e PGPASSWORD="${PG_PASSWORD:?PG_PASSWORD es requerido}" \
        "$DOCKER_CONTAINER" \
        psql --username="${PG_USER:?PG_USER es requerido}" -d postgres \
        -c "DROP DATABASE IF EXISTS \"${TARGET_DB}\";"

    echo "$LOG_PREFIX Creando base de datos '$TARGET_DB'..."
    docker exec \
        -e PGPASSWORD="${PG_PASSWORD}" \
        "$DOCKER_CONTAINER" \
        psql --username="${PG_USER}" -d postgres \
        -c "CREATE DATABASE \"${TARGET_DB}\" ENCODING 'UTF8';"

    echo "$LOG_PREFIX Restaurando desde: $BACKUP_FILE"

    if [[ "$BACKUP_FILE" == *.gz ]]; then
        gunzip -c "$BACKUP_FILE" | docker exec -i \
            -e PGPASSWORD="${PG_PASSWORD}" \
            "$DOCKER_CONTAINER" \
            psql --username="${PG_USER}" --dbname="$TARGET_DB"
    else
        docker exec -i \
            -e PGPASSWORD="${PG_PASSWORD}" \
            "$DOCKER_CONTAINER" \
            psql --username="${PG_USER}" --dbname="$TARGET_DB" < "$BACKUP_FILE"
    fi
}

# --------------------------------------------------------------------------- #
#  Ejecutar según el tipo de base de datos
# --------------------------------------------------------------------------- #
case "$DOCKER_DB_TYPE" in
    mysql)
        restore_mysql_docker
        ;;
    postgresql|postgres|pg)
        restore_pg_docker
        ;;
    *)
        echo "[ERROR] DOCKER_DB_TYPE no reconocido: '$DOCKER_DB_TYPE'"
        echo "        Valores válidos: mysql, postgresql"
        exit 1
        ;;
esac

echo "$LOG_PREFIX ✅ Restauración en Docker completada correctamente en: '$TARGET_DB'"
