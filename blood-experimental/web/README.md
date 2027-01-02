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
