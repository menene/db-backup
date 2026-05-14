#!/bin/bash
# =============================================================================
#  docker/backup.sh
#  Respalda bases de datos MySQL o PostgreSQL que corren dentro de contenedores
#  Docker, sin necesidad de tener los clientes instalados en el host.
#
#  El dump se ejecuta DENTRO del contenedor con docker exec, y el resultado
#  se comprime y guarda en el sistema de archivos del host.
#
#  Uso:
#    ./docker/backup.sh              # usa .env en la raíz del repo
#    ./docker/backup.sh /ruta/.env   # archivo env personalizado
#
#  Variables de entorno requeridas (además de las normales):
#    DOCKER_DB_TYPE        → "mysql" o "postgresql"
#    DOCKER_CONTAINER      → nombre o ID del contenedor
#
#  Forma de obtener el nombre del contenedor:
#    docker ps --format "table {{.Names}}\t{{.Image}}"
# =============================================================================

set -euo pipefail

# --------------------------------------------------------------------------- #
#  Cargar variables de entorno
# --------------------------------------------------------------------------- #
ENV_FILE="${1:-$(dirname "$0")/../.env}"

if [[ ! -f "$ENV_FILE" ]]; then
    echo "[ERROR] Archivo .env no encontrado en: $ENV_FILE"
    echo "        Copiar .env.example a .env y completar las credenciales."
    exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

# --------------------------------------------------------------------------- #
#  Validar variables de Docker
# --------------------------------------------------------------------------- #
DOCKER_DB_TYPE="${DOCKER_DB_TYPE:?DOCKER_DB_TYPE es requerido (mysql o postgresql)}"
DOCKER_CONTAINER="${DOCKER_CONTAINER:?DOCKER_CONTAINER es requerido}"

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[Docker Backup][$TIMESTAMP]"

# --------------------------------------------------------------------------- #
#  Verificar que Docker esté instalado y el contenedor esté corriendo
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

echo "$LOG_PREFIX Contenedor objetivo: $DOCKER_CONTAINER ($DOCKER_DB_TYPE)"

# --------------------------------------------------------------------------- #
#  Función: respaldar MySQL desde Docker
# --------------------------------------------------------------------------- #
backup_mysql_docker() {
    local db_name="$1"
    local backup_dir="${MYSQL_BACKUP_DIR:-/var/backups/mysql}"
    local filename="${backup_dir}/${db_name}_${TIMESTAMP}.sql.gz"

    mkdir -p "$backup_dir"

    echo "$LOG_PREFIX Respaldando MySQL '$db_name' desde contenedor '$DOCKER_CONTAINER'..."

    # docker exec corre mysqldump dentro del contenedor;
    # la salida se canaliza directamente al host y se comprime.
    docker exec "$DOCKER_CONTAINER" \
        mysqldump \
            --user="${MYSQL_USER:?MYSQL_USER es requerido}" \
            --password="${MYSQL_PASSWORD:?MYSQL_PASSWORD es requerido}" \
            --single-transaction \
            --routines \
            --triggers \
            --events \
            --hex-blob \
            --set-gtid-purged=OFF \
            "$db_name" \
        | gzip -9 > "$filename"

    local size
    size=$(du -sh "$filename" | cut -f1)
    echo "$LOG_PREFIX ✓ Guardado: $filename ($size)"
}

backup_all_mysql_docker() {
    local backup_dir="${MYSQL_BACKUP_DIR:-/var/backups/mysql}"
    mkdir -p "$backup_dir"

    echo "$LOG_PREFIX Obteniendo lista de bases de datos MySQL en el contenedor..."

    local databases
    databases=$(docker exec "$DOCKER_CONTAINER" \
        mysql \
            --user="${MYSQL_USER:?MYSQL_USER es requerido}" \
            --password="${MYSQL_PASSWORD:?MYSQL_PASSWORD es requerido}" \
            --skip-column-names \
            -e "SHOW DATABASES WHERE \`Database\` NOT IN ('information_schema','performance_schema','mysql','sys');")

    if [[ -z "$databases" ]]; then
        echo "$LOG_PREFIX [AVISO] No se encontraron bases de datos de usuario."
        exit 0
    fi

    while IFS= read -r db; do
        backup_mysql_docker "$db"
    done <<< "$databases"
}

# --------------------------------------------------------------------------- #
#  Función: respaldar PostgreSQL desde Docker
# --------------------------------------------------------------------------- #
backup_pg_docker() {
    local db_name="$1"
    local backup_dir="${PG_BACKUP_DIR:-/var/backups/postgresql}"
    local filename="${backup_dir}/${db_name}_${TIMESTAMP}.sql.gz"

    mkdir -p "$backup_dir"

    echo "$LOG_PREFIX Respaldando PostgreSQL '$db_name' desde contenedor '$DOCKER_CONTAINER'..."

    # PGPASSWORD se pasa como variable de entorno dentro de docker exec con -e.
    docker exec \
        -e PGPASSWORD="${PG_PASSWORD:?PG_PASSWORD es requerido}" \
        "$DOCKER_CONTAINER" \
        pg_dump \
            --username="${PG_USER:?PG_USER es requerido}" \
            --format=plain \
            --no-owner \
            --no-acl \
            "$db_name" \
        | gzip -9 > "$filename"

    local size
    size=$(du -sh "$filename" | cut -f1)
    echo "$LOG_PREFIX ✓ Guardado: $filename ($size)"
}

backup_all_pg_docker() {
    local backup_dir="${PG_BACKUP_DIR:-/var/backups/postgresql}"
    mkdir -p "$backup_dir"

    echo "$LOG_PREFIX Obteniendo lista de bases de datos PostgreSQL en el contenedor..."

    local databases
    databases=$(docker exec \
        -e PGPASSWORD="${PG_PASSWORD:?PG_PASSWORD es requerido}" \
        "$DOCKER_CONTAINER" \
        psql \
            --username="${PG_USER:?PG_USER es requerido}" \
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
        backup_pg_docker "$db"
    done <<< "$databases"
}

# --------------------------------------------------------------------------- #
#  Ejecutar según el tipo de base de datos
# --------------------------------------------------------------------------- #
case "$DOCKER_DB_TYPE" in
    mysql)
        if [[ -n "${MYSQL_DATABASE:-}" ]]; then
            backup_mysql_docker "$MYSQL_DATABASE"
        else
            backup_all_mysql_docker
        fi
        ;;
    postgresql|postgres|pg)
        if [[ -n "${PG_DATABASE:-}" ]]; then
            backup_pg_docker "$PG_DATABASE"
        else
            backup_all_pg_docker
        fi
        ;;
    *)
        echo "[ERROR] DOCKER_DB_TYPE no reconocido: '$DOCKER_DB_TYPE'"
        echo "        Valores válidos: mysql, postgresql"
        exit 1
        ;;
esac

echo "$LOG_PREFIX ✅ Respaldo desde Docker finalizado correctamente."

# --------------------------------------------------------------------------- #
#  NOTAS
# --------------------------------------------------------------------------- #
#
#  Diferencia con los scripts normales (mysql/backup.sh, postgresql/backup.sh):
#    - No se requiere instalar mysqldump ni pg_dump en el host.
#    - El dump se ejecuta dentro del contenedor con `docker exec`.
#    - El archivo resultante se guarda en el host, no dentro del contenedor.
#
#  Con docker-compose, se puede usar el nombre del servicio:
#    DOCKER_CONTAINER=nombre_proyecto-db-1
#    o con versiones antiguas: DOCKER_CONTAINER=nombre_proyecto_db_1
#
#  Para ver los contenedores activos:
#    docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}"
#
#  Para inspeccionar variables de entorno dentro del contenedor:
#    docker exec <contenedor> env | grep -E "MYSQL|POSTGRES"
