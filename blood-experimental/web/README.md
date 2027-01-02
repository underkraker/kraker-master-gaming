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
