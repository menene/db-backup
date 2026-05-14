# 🗄️ Guía de Respaldo y Restauración de Bases de Datos

Referencia práctica y lista para producción para respaldar, restaurar y transferir bases de datos MySQL y PostgreSQL.

---

## 📁 Estructura del Repositorio

```
db-backup-guide/
├── .env.example            # Plantilla para variables de entorno
├── mysql/
│   ├── backup.sh           # Respaldo completo/incremental de MySQL
│   └── restore.sh          # Restauración de MySQL desde dump
├── postgresql/
│   ├── backup.sh           # Respaldo completo de PostgreSQL
│   └── restore.sh          # Restauración de PostgreSQL desde dump
├── docker/
│   ├── backup.sh           # Respaldo desde contenedores Docker (MySQL o PostgreSQL)
│   └── restore.sh          # Restauración hacia contenedores Docker
├── transfer/
│   ├── send_rsync.sh       # Envía respaldos a servidor remoto vía rsync
│   └── send_scp.sh         # Envía respaldos a servidor remoto vía scp
├── cloud/
│   ├── upload_mega.sh      # Sube respaldos a MEGA (rclone, megatools o MegaSync)
│   └── upload_gdrive.sh    # Sube respaldos a Google Drive (rclone)
└── cron/
    ├── crontab.example     # Expresiones cron listas para usar
    └── setup_cron.md       # Guía paso a paso para configurar cron
```

---

## ⚙️ Requisitos Previos

| Herramienta | Propósito | Instalación |
|-------------|-----------|-------------|
| `mysqldump` / `mysql` | Respaldo y restauración de MySQL | Incluido con el cliente MySQL |
| `pg_dump` / `psql` | Respaldo y restauración de PostgreSQL | Incluido con el cliente PostgreSQL |
| `rsync` | Transferencia segura a servidor remoto | `apt install rsync` |
| `rclone` | Subida a la nube (Google Drive, MEGA, S3, etc.) | [rclone.org](https://rclone.org/install/) |
| `megatools` *(opcional)* | Alternativa CLI nativa para MEGA | `apt install megatools` |
| `MegaSync` *(opcional)* | Cliente de escritorio de MEGA con sincronización automática | [mega.io/desktop](https://mega.io/desktop) |
| `docker` | Ejecutar respaldos desde contenedores en ejecución | [docs.docker.com](https://docs.docker.com/engine/install/) |

---

## 🚀 Inicio Rápido

### 1. Configurar variables de entorno

```bash
cp .env.example .env
nano .env   # completar con las credenciales
```

### 2. Dar permisos de ejecución a los scripts

```bash
chmod +x mysql/*.sh postgresql/*.sh transfer/*.sh cloud/*.sh
```

### 3. Ejecutar el primer respaldo

```bash
# MySQL
./mysql/backup.sh

# PostgreSQL
./postgresql/backup.sh
```

### 4. Automatizar con cron

Ver [`cron/setup_cron.md`](cron/setup_cron.md) para instrucciones detalladas.

---

## 🐳 Respaldos con Docker

Cuando la base de datos corre dentro de un contenedor Docker, se utilizan los scripts en `docker/` en lugar de los de `mysql/` o `postgresql/`. La diferencia principal es que el dump se ejecuta **dentro del contenedor** con `docker exec`, sin necesidad de instalar clientes en el host.

### Configuración en `.env`

```bash
DOCKER_DB_TYPE=mysql             # "mysql" o "postgresql"
DOCKER_CONTAINER=my_db_container # nombre del contenedor (ver: docker ps)
```

### Ejecutar respaldo desde Docker

```bash
chmod +x docker/*.sh

# Respaldar (usa DOCKER_DB_TYPE del .env)
./docker/backup.sh

# Restaurar
./docker/restore.sh /var/backups/mysql/mydb_20240101_020000.sql.gz
```

### Cómo obtener el nombre del contenedor

```bash
docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}"
```

### Con docker-compose

```bash
# El nombre del contenedor sigue el patrón: <proyecto>-<servicio>-<número>
# Ejemplo: mi-app-db-1
docker compose ps
```

### Diferencia con los scripts normales

| Aspecto | `mysql/backup.sh` | `docker/backup.sh` |
|---------|------------------|--------------------|
| Requiere cliente en el host | Sí | No |
| Conexión | Red / socket local | `docker exec` |
| Contenedor necesario | No | Sí (debe estar corriendo) |
| Archivo de salida | En el host | En el host |

---

## 🔐 Buenas Prácticas de Seguridad

- **No se deben escribir contraseñas directamente** en los scripts. Es necesario usar archivos `.env` o archivos de credenciales (`.my.cnf`, `.pgpass`).
- **Es necesario restringir los permisos** en archivos de credenciales: `chmod 600 .env`
- **Se recomienda cifrar los respaldos sensibles** antes de subirlos a la nube.
- **Es indispensable probar las restauraciones** regularmente — un respaldo que nunca se ha restaurado no es un respaldo.
- **Se deben rotar los respaldos antiguos** para evitar llenar el almacenamiento.

---

## 📚 Conceptos Clave

### ¿Por qué hacer respaldos?
- Falla de hardware
- Borrado accidental o corrupción de datos
- Ransomware / incidentes de seguridad
- Migración entre servidores
- Recuperación a un punto en el tiempo

### Tipos de Respaldo

| Tipo | Descripción | Herramienta |
|------|-------------|-------------|
| **Lógico** | Dump SQL legible por humanos | `mysqldump`, `pg_dump` |
| **Físico** | Copia de archivos de datos en crudo | `xtrabackup`, copia a nivel de archivo |
| **Completo** | Snapshot completo de la base de datos | — |
| **Incremental** | Solo los cambios desde el último respaldo | Binary logs (MySQL) |

### Subida a MEGA: tres métodos disponibles

| Método | Descripción | Cuándo usarlo |
|--------|-------------|---------------|
| **rclone** | CLI que soporta 70+ proveedores | Recomendado para servidores |
| **megatools** | CLI nativo de MEGA (`megaput`) | Servidores sin interfaz gráfica |
| **MegaSync** | Cliente de escritorio de MEGA | Cuando ya se tiene MegaSync instalado |

MegaSync funciona copiando los archivos a su carpeta local de sincronización (`MEGASYNC_FOLDER` en `.env`). El cliente los sube a MEGA automáticamente en segundo plano.

---

### La Regla 3-2-1
> Es necesario mantener **3** copias de los datos, en **2** medios distintos, con **1** copia fuera del sitio.
