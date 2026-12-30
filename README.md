# KRAKER MASTER v3.3 GAMING

Panel SSH/TLS/BadVPN para juegos, con BBR, watchdog y diagnóstico. La instalación
predeterminada solo actualiza archivos del panel y respalda el código anterior.
No reinicia los servicios ni altera el firewall automáticamente.

## Instalación
Descarga desde la URL fija del archivo install.sh (consulta el historial del
repositorio), revisa su contenido y ejecuta `sudo bash install.sh --panel-only`.
Para solamente validar el paquete utiliza `bash install.sh --check`.
En una VPS de pruebas nueva, `sudo bash install.sh --provision` configura los
servicios obligatorios y sí puede reiniciar servicios. No uses esta opción a
ciegas sobre un servidor de producción.

Código fuente y guía completa: [kraker_panel_v33](kraker_panel_v33).
El paquete codificado base64 se descarga desde un commit fijo y se verifica por SHA256.

Los puertos originales se mantienen; BadVPN nuevo escucha en loopback y requiere
reenvío SSH autenticado. La latencia del juego y la instalación de producción
no han sido verificadas; las pruebas locales usan componentes simulados.
