# ============================================================
#  cron/setup_cron.md
#  Cómo automatizar respaldos de bases de datos usando cron
# ============================================================

# Configuración de Respaldos Automatizados con Cron

Cron es un planificador de tareas Unix que ejecuta comandos en momentos específicos.
Es la forma estándar de automatizar respaldos en servidores Linux.

---

## Cómo Funciona Cron

Una entrada de crontab tiene 5 campos de tiempo seguidos del comando:

```
┌─────────────  minuto        (0-59)
│ ┌───────────  hora          (0-23)
│ │ ┌─────────  día del mes   (1-31)
│ │ │ ┌───────  mes           (1-12)
│ │ │ │ ┌─────  día de semana (0-6, 0=Domingo)
│ │ │ │ │
* * * * *  comando a ejecutar
```

---

## Paso 1 — Dar Permisos de Ejecución a los Scripts

```bash
chmod +x /ruta/a/db-backup-guide/mysql/backup.sh
chmod +x /ruta/a/db-backup-guide/postgresql/backup.sh
chmod +x /ruta/a/db-backup-guide/transfer/send_rsync.sh
chmod +x /ruta/a/db-backup-guide/cloud/upload_gdrive.sh
```

---

## Paso 2 — Abrir tu Crontab

```bash
crontab -e
```

Esto abre el crontab del usuario actual en el editor de texto predeterminado.
Para ver sin editar: `crontab -l`

> ⚠️ **Es necesario usar siempre rutas absolutas** en los comandos de cron. Cron se ejecuta con un
> entorno mínimo — no tiene el PATH del shell.

---

## Paso 3 — Agregar tus Tareas de Respaldo

Ver `crontab.example` para entradas listas para copiar y pegar. A continuación se muestran algunos horarios comunes:

### Respaldo diario a las 2:00 AM
```cron
0 2 * * * /ruta/a/db-backup-guide/mysql/backup.sh >> /var/log/db-backup.log 2>&1
```

### Respaldo diario a las 3:00 AM (PostgreSQL)
```cron
0 3 * * * /ruta/a/db-backup-guide/postgresql/backup.sh >> /var/log/db-backup.log 2>&1
```

### Transferencia al servidor remoto a las 4:00 AM (30 min después de terminar el respaldo)
```cron
0 4 * * * /ruta/a/db-backup-guide/transfer/send_rsync.sh >> /var/log/db-backup.log 2>&1
```

### Subida a Google Drive a las 4:30 AM
```cron
30 4 * * * /ruta/a/db-backup-guide/cloud/upload_gdrive.sh >> /var/log/db-backup.log 2>&1
```

### Respaldo completo semanal cada domingo a la 1:00 AM
```cron
0 1 * * 0 /ruta/a/db-backup-guide/mysql/backup.sh >> /var/log/db-backup-semanal.log 2>&1
```

---

## Paso 4 — Redirigir la Salida a un Archivo de Log

Siempre redirige stdout y stderr a un archivo de log:

```bash
comando >> /var/log/db-backup.log 2>&1
```

- `>>` agrega al log (no sobreescribe)
- `2>&1` envía stderr al mismo lugar que stdout
- Sin redirección, cron envía la salida por correo (generalmente mal configurado)

---

## Paso 5 — Verificar que Cron Esté Activo

```bash
# Verificar si el demonio cron está activo
systemctl status cron        # Debian/Ubuntu
systemctl status crond       # CentOS/RHEL

# Ver actividad reciente de cron en los logs del sistema
grep CRON /var/log/syslog | tail -20

# Ver el log de respaldo en tiempo real
tail -f /var/log/db-backup.log
```

---

## Expresiones de Tiempo Útiles en Cron

| Horario | Expresión Cron |
|---------|----------------|
| Cada minuto | `* * * * *` |
| Cada 5 minutos | `*/5 * * * *` |
| Cada hora | `0 * * * *` |
| Diario a las 2:00 AM | `0 2 * * *` |
| Diario a medianoche | `0 0 * * *` |
| Cada domingo a la 1:00 AM | `0 1 * * 0` |
| El 1° de cada mes a las 3:00 AM | `0 3 1 * *` |
| Lun–Vie a las 8:00 AM | `0 8 * * 1-5` |

> 💡 Usa [crontab.guru](https://crontab.guru) para construir y probar expresiones cron visualmente.

---

## Variables de Entorno en Cron

Cron tiene un entorno mínimo. Si los scripts dependen de variables de entorno,
es necesario cargarlas explícitamente:

```bash
# Opción 1: Definirlas al inicio del crontab
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
HOME=/root

# Opción 2: Cargar el .env dentro del script (ya hecho en nuestros scripts)
source /ruta/a/.env
```

---

## Errores Comunes en Cron

| Problema | Causa | Solución |
|----------|-------|----------|
| El script corre manualmente pero no en cron | PATH no definido | Usar rutas absolutas en todo |
| Sin salida, sin log | No se redirige stderr | Agregar `>> logfile 2>&1` |
| "Permiso denegado" | Script sin permisos de ejecución | `chmod +x script.sh` |
| El respaldo corre pero está vacío | Credenciales incorrectas en el entorno de cron | Cargar `.env` en el script |
| Desfase de reloj | Hora del sistema incorrecta | Instalar `ntp`: `apt install ntp` |

---

## Crontab del Sistema (para respaldos a nivel de servidor)

Si ejecutas como root o quieres tareas a nivel de sistema, usa `/etc/crontab`
(que tiene un campo adicional de "usuario"):

```bash
# /etc/crontab
# m  h  dom mes sem  usuario  comando
  0  2  *   *   *    root     /ruta/a/mysql/backup.sh >> /var/log/db-backup.log 2>&1
```

O coloca un script en `/etc/cron.daily/`, `/etc/cron.weekly/`, etc.
