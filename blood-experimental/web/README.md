# KRAKER MASTER · Gaming Control (web privada)

Complemento del panel de terminal v3.3 + Blood. Se escucha **solo en
127.0.0.1:8787**. No habilita UFW, no cambia SSH ni hace públicos sus puertos.
No utilizar directamente en Internet, ni detrás de un proxy público.

## Instalar en Ubuntu 24.04

Requiere KRAKER instalado y el ejecutable Blood en /opt/kraker/kraker-blood
(instal-dashboard.sh, install-pro.sh o install-menu.sh). Desde la VPS root:

```bash
cd /root/kraker-master-gaming/blood-experimental
git pull --ff-only origin blood-experimental
bash web/install-web.sh
```

El instalador usa los paquetes oficiales de Ubuntu python3-fastapi y
python3-uvicorn si faltan. Crea un servicio web no privilegiado mediante
DynamicUser y un temporizador separado que publica únicamente el **número**
de usuarios registrados, nunca nombres, contraseñas, ni el archivo de usuarios.
Genera una contraseña aleatoria, guardada con permisos 0600. No la compartas.
Para consultarla desde la VPS: `cat /etc/kraker-web/password`.

Desde otra terminal de tu PC (Windows PowerShell o CMD, no desde la VPS):

```bash
ssh -N -L 127.0.0.1:8787:127.0.0.1:8787 root@IP_DE_TU_VPS
```

Si SSH usa otro puerto, añade `-p PUERTO`. Mantén esta ventana abierta.
Abre http://127.0.0.1:8787 en tu navegador. Usuario: admin. Contraseña:
la generada por el instalador. La autenticación HTTP Basic es para el túnel
SSH cifrado, no para HTTP público. Cierra el túnel al terminar.

## Funciones

- RAM, carga, uptime, BBR, qdisc y estado systemd en vivo.
- Puertos TCP locales y contador de usuarios registrados (no sesiones).
- Ejecutar el diagnóstico Blood de 15 rondas; no es ping a un juego.
  Una sola prueba concurrente y pausa de 20 s entre pruebas.
- Resultado de la última prueba web en memoria (se borra al reiniciar el web).
- Las acciones administrativas mutables siguen en `kraker` por terminal.
  No hay ejecución arbitraria de comandos ni permisos root en la app web.

## Verificar y detener

`systemctl status kraker-web.service kraker-web-snapshot.timer`

`systemctl stop kraker-web.service kraker-web-snapshot.timer`

Para volver a iniciar, usa `systemctl start kraker-web.service kraker-web-snapshot.timer`.
El instalador se detiene si existe una instalación anterior o el puerto está
ocupado; no sobrescribe archivos ni reinicia servicios del túnel.

## Pruebas

`python3 test_web.py` (requiere httpx además de FastAPI). Pruebas ASGI
de autenticación, Host/loopback, solicitudes de origen ajeno, assets,
respuesta de datos, resultados de diagnóstico simulados, limitación de
pruebas y ausencia de endpoint de comandos. Se verificó sintaxis de Python,
JavaScript y shell. No se realizó instalación real en la VPS.

## Acceso directo por IP (HTTPS restringido)

El instalador unificado `../install-all.sh --direct IP_VPS [IP_CLIENTE]`
instala el panel de terminal, Blood, dashboard y web en una VPS Ubuntu 24.04
x86_64. Si ya están instalados, reconoce las versiones conocidas y conserva
servicios y contraseña. En una VPS nueva sí provisiona servicios. Para
acceso solo privado, omite `--direct`.

La opción directa crea un servicio web independiente en **TCP 8443** con
TLS y permite solo la IPv4 pública desde la sesión SSH actual (o la indicada
explícitamente). Si UFW está activo añade una regla limitada a esa IP, sin
habilitar UFW ni tocar puertos de juegos. Si UFW está inactivo el control de
acceso de la aplicación bloquea otras direcciones, pero el socket TLS es
alcanzable. Revisa también el firewall del proveedor. No se exponen acciones
mutables ni comandos root. Se conserva el servidor privado en 8787.

Ejemplo (conéctate desde la misma Wi-Fi que usarás en Chrome, sin la VPN):

```bash
cd /root/kraker-master-gaming/blood-experimental
git pull --ff-only origin blood-experimental
bash install-all.sh --direct IP_DE_TU_VPS
```

Desde el teléfono abre `https://IP_DE_TU_VPS:8443` **después de instalar
la CA privada**. La CA pública está en `/etc/kraker-web-direct/ca.crt`.
Transfiérela por SFTP/SCP autenticados, o copia solo el PEM público que
muestra `cat /etc/kraker-web-direct/ca.crt` a un archivo .crt. Comprueba
la huella SHA256 impresa por el instalador (se puede consultar con
`openssl x509 -in /etc/kraker-web-direct/ca.crt -noout -fingerprint -sha256`).
Instala esa CA en el dispositivo desde los ajustes de seguridad/credenciales
si el navegador admite CAs de usuario. Es una configuración privada de
confianza; no omitas avisos TLS ni compartas `ca.key`, `tls.key` o
`password`. El certificado del servidor contiene la IP exacta y vence
en 365 días; necesita renovación antes de vencer. La CA dura 5 años.
No es un certificado de una CA pública.

Sin CA instalada el navegador rechazará la conexión o mostrará advertencia.
Si se cambia de Wi-Fi/IP pública, desde la nueva conexión SSH:

```bash
bash /root/kraker-master-gaming/blood-experimental/web/install-direct.sh --refresh-ip
```

Esto reinicia **solo** el servicio web HTTPS, no los túneles de juego. Las
reglas UFW antiguas no se borran automáticamente; el servidor web ya no
acepta la IP anterior. Para detener el acceso directo:
`systemctl disable --now kraker-web-https.service`. No modifica la
instalación privada.

Validado localmente: autenticación y allowlist de origen/Host/HTTPS,
protección de POST, petición real de TLS con certificado de IP y CA privada,
401 sin contraseña, 200 con contraseña y rechazo de CA no confiada. No se
ha ejecutado el instalador de sistema en la VPS.

## Administración real (usuarios, firewall, servicios)

Actualización de una instancia web ya instalada:
```bash
cd /root/kraker-master-gaming/blood-experimental
git pull --ff-only origin blood-experimental
bash web/admin/install-admin.sh
```

El instalador único también incluye esta actualización para instalaciones
nuevas. Se actualizan las interfaces privada/HTTPS existentes y se reinician
solo los servicios web que estaban activos. Las conexiones de juegos no
se reinician durante la instalación de la interfaz.

El servidor web sigue siendo no privilegiado. Un grupo local dedicado
autoriza acceso a un socket Unix 0660 activado por systemd. El proceso root
separado admite exclusivamente las acciones fijas del broker, valida
parámetros y confirmación, no utiliza shell interpolado por el usuario y
no tiene listener de red. Registra solo nombre de acción y resultado,
nunca contraseñas ni argumentos. Las acciones se ejecutan de una en una.
No concedas el grupo kraker-web-control a otros usuarios.

Funciones: crear/listar/eliminar cuentas Linux SSH registradas, bloquear
vencidas, puertos UFW TCP/UDP con origen explícito limitado, reglas estándar
SSH/TLS, servicios permitidos (iniciar/detener/reiniciar/logs), configurar
SSL/WS/Stunnel, Dropbear, BadVPN, BBR, Fail2Ban, Watchdog, diagnóstico de
TTY/P2P/sistema, instalación rápida y preparación de paquete. El panel
muestra contraseña generada solo al crear la cuenta. La cuenta tiene shell
Bash; el límite TTY es orientativo. Solo se eliminan cuentas administradas
sin grupos adicionales distintos del propio grupo y users; se conserva
el directorio home.

No se permite activar/desactivar el firewall global, abrir los puertos
privados 7100/7200/7300/8787/8443, eliminar reglas preexistentes ni ejecutar
órdenes arbitrarias. Una regla UFW no es un listener ni configura el
firewall del proveedor. Para puertos personalizados indicar una IP o
red hasta /24 IPv4 o /64 IPv6; las reglas estándar conservan el
comportamiento del panel original. La desinstalación total del panel
permanece en terminal. Las configuraciones de servicios pueden cortar
sesiones existentes y requieren confirmación explícita.

Validación local: `python3 web/admin/test_broker.py` desde la carpeta
blood-experimental, con comandos de sistema simulados; `python3 web/test_web.py`
para HTTP, confirmaciones de origen, límite de solicitudes y consultas
al broker simulado. No se crearon usuarios, abrieron puertos ni cambiaron
servicios en el servidor real durante esta validación.
