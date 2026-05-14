#!/bin/bash
# =============================================================================
#  cloud/upload_mega.sh
#  Sube archivos de respaldo a MEGA cloud storage.
#
#  Este script soporta dos métodos:
#    Método A: megatools (CLI) — más simple, funciona en servidores sin interfaz gráfica
#    Método B: rclone con MEGA — recomendado, misma herramienta que Google Drive
#
#  ─── Método A: megatools ───────────────────────────────────────────────────
#  Instalar:
#    Ubuntu/Debian:  sudo apt install megatools
#    Desde fuente:   https://megatools.megous.com
#
#  ─── Método B: rclone (recomendado) ───────────────────────────────────────
#  Configurar:
#    rclone config
#    → Nuevo remoto → nombre "mega" → tipo "mega"
#    → Ingresar el correo y contraseña de MEGA
#
#  ─── Método C: MegaSync (cliente de escritorio) ────────────────────────────
#  MegaSync mantiene una carpeta local sincronizada automáticamente con MEGA.
#  No requiere configuración adicional de CLI: basta con copiar los archivos
#  a la carpeta de sincronización y MegaSync los sube en segundo plano.
#
#  Instalar:
#    https://mega.io/desktop  (Linux, Windows, macOS)
#    Linux CLI: sudo apt install megasync
#
#  Uso:
#    ./cloud/upload_mega.sh [directorio_local]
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

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_PREFIX="[MEGA Upload][$TIMESTAMP]"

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
#  Detectar qué método usar
# --------------------------------------------------------------------------- #
if command -v rclone &> /dev/null && rclone listremotes 2>/dev/null | grep -q "^mega:"; then
    METHOD="rclone"
elif command -v megaput &> /dev/null; then
    METHOD="megatools"
elif [[ -n "${MEGASYNC_FOLDER:-}" && -d "${MEGASYNC_FOLDER}" ]]; then
    METHOD="megasync"
else
    echo "[ERROR] No se encontró ningún método disponible para subir a MEGA."
    echo ""
    echo "  Opción 1 (recomendada): Configurar rclone con MEGA"
    echo "    rclone config → nuevo remoto → tipo: mega"
    echo ""
    echo "  Opción 2: Instalar megatools"
    echo "    sudo apt install megatools"
    echo ""
    echo "  Opción 3: Instalar MegaSync y definir MEGASYNC_FOLDER en .env"
    echo "    https://mega.io/desktop"
    exit 1
fi

echo "$LOG_PREFIX Usando método: $METHOD"

# --------------------------------------------------------------------------- #
#  Subir usando rclone
# --------------------------------------------------------------------------- #
upload_rclone() {
    local src="$1"
    local dest_name
    dest_name=$(basename "$src")
    local remote_dest="mega:${RCLONE_BACKUP_FOLDER:-db-backups}/${dest_name}"

    echo "$LOG_PREFIX Subiendo: $src → $remote_dest (rclone)"

    rclone copy \
        "$src/" \
        "$remote_dest" \
        --progress \
        --transfers=2 \         # MEGA es más lento, mantener pocas transferencias paralelas
        --retries=5 \
        --log-level=INFO

    echo "$LOG_PREFIX ✓ Completado: $remote_dest"
}

# --------------------------------------------------------------------------- #
#  Subir usando megatools
# --------------------------------------------------------------------------- #
upload_megatools() {
    local src="$1"

    # megatools necesita credenciales — escribir un archivo de configuración temporal
    MEGA_CFG=$(mktemp)
    chmod 600 "$MEGA_CFG"

    cat > "$MEGA_CFG" <<EOF
[Login]
Username=${MEGA_EMAIL:?MEGA_EMAIL es requerido}
Password=${MEGA_PASSWORD:?MEGA_PASSWORD es requerido}
EOF

    trap 'rm -f "$MEGA_CFG"' RETURN

    # Crear carpeta remota si no existe
    megamkdir \
        --config="$MEGA_CFG" \
        "${MEGA_BACKUP_FOLDER:-/Root/db-backups}" 2>/dev/null || true

    echo "$LOG_PREFIX Subiendo directorio: $src (megatools)"

    # Subir todos los archivos .sql.gz
    find "$src" -name "*.sql.gz" | while IFS= read -r file; do
        echo "$LOG_PREFIX  → Subiendo: $(basename "$file")"
        megaput \
            --config="$MEGA_CFG" \
            --path="${MEGA_BACKUP_FOLDER:-/Root/db-backups}/" \
            "$file"
        echo "$LOG_PREFIX  ✓ Subido: $(basename "$file")"
    done
}

# --------------------------------------------------------------------------- #
#  Subir usando MegaSync (copiar a la carpeta local sincronizada)
# --------------------------------------------------------------------------- #
upload_megasync() {
    local src="$1"
    local dest_name
    dest_name=$(basename "$src")
    local dest_dir="${MEGASYNC_FOLDER}/${dest_name}"

    echo "$LOG_PREFIX Copiando a carpeta MegaSync: $src → $dest_dir"
    mkdir -p "$dest_dir"

    # Copiar solo archivos .sql.gz nuevos o modificados
    rsync --archive --update --human-readable "$src/" "$dest_dir/"

    echo "$LOG_PREFIX ✓ Archivos copiados. MegaSync los sincronizará en segundo plano."
    echo "$LOG_PREFIX   Carpeta: $dest_dir"
}

# --------------------------------------------------------------------------- #
#  Ejecutar subidas
# --------------------------------------------------------------------------- #
for SRC in "${SOURCES[@]}"; do
    if [[ ! -d "$SRC" ]]; then
        echo "$LOG_PREFIX [AVISO] Directorio no encontrado, omitiendo: $SRC"
        continue
    fi

    case "$METHOD" in
        rclone)     upload_rclone "$SRC" ;;
        megatools)  upload_megatools "$SRC" ;;
        megasync)   upload_megasync "$SRC" ;;
    esac
done

echo "$LOG_PREFIX ✅ Todas las subidas a MEGA completadas."

# --------------------------------------------------------------------------- #
#  NOTAS PARA ESTUDIANTES
# --------------------------------------------------------------------------- #
#
#  Comandos de megatools:
#    megals                    # Listar archivos en MEGA
#    megaget /Root/archivo.gz  # Descargar un archivo
#    megarm /Root/respaldo/    # Eliminar una carpeta remota
#    megadf                    # Verificar cuota de almacenamiento
#
#  MEGA capa gratuita otorga 20 GB. Para producción, se recomienda considerar planes de pago o S3.
#
#  MegaSync vs megatools vs rclone:
#    MegaSync   → Cliente de escritorio con interfaz gráfica. Se sincroniza automáticamente.
#                 Ideal cuando ya se tiene MegaSync instalado en el servidor.
#    megatools  → Herramienta CLI ligera. Útil en servidores sin interfaz gráfica.
#    rclone     → Más flexible y estable. Soporta múltiples proveedores de nube.
