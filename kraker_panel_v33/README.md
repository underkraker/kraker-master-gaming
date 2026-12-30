# KRAKER MASTER v3.3 GAMING — candidato de prueba

Panel para clientes de túneles SSH/SSL y UDP encapsulado, orientado a juegos
móviles. Basado en v3.2 y conserva el esquema de servicios de tu v3.1.

## Actualiza sin reiniciar servicios

En Windows CMD, descarga el paquete en Descargas y súbelo:

    scp -P 22 "%USERPROFILE%\Downloads\KRAKER_MASTER_v3.3_GAMING.tar.gz" root@TU_IP_VPS:/root/

Si tu SSH usa 22022, sustituye 22 por 22022 en SCP.

En la VPS, mantén una segunda conexión SSH o consola del proveedor disponible.
Verifica SHA256 con el valor entregado junto al archivo; después:

    cd /root
    sha256sum KRAKER_MASTER_v3.3_GAMING.tar.gz
    mkdir -p kraker-v33-prueba
    tar -xzf KRAKER_MASTER_v3.3_GAMING.tar.gz -C kraker-v33-prueba
    cd kraker-v33-prueba/kraker_panel_v33
    bash install.sh --check
    sudo bash install.sh --panel-only

Esta última acción copia código validado a /opt/kraker y guarda automáticamente
el código anterior y el estado en /opt/kraker-backup.XXXXXXXX. No instala
paquetes, modifica firewall, ni reinicia servicios. Los servicios que estaban
activos siguen ejecutando su proceso anterior; cuando se reinicien usarán
la versión nueva. Los timers existentes pueden usar el código nuevo.

    sudo kraker
    sudo kraker gaming

## Conexión con los clientes

| Protocolo | Puerto | Uso |
|---|---|---|
| OpenSSH | 22 o 22022 | Acceso de administrador, no reconfigurado |
| Dropbear | TCP 80, 143, 442 | SSH autenticado |
| TLS | TCP 443 | SSH cifrado con TLS 1.2+ |
| HTTP upgrade heredado sobre TLS | TCP 443 | Payload anterior, raw SSH tras respuesta 101 |
| WebSocket binario estándar sobre TLS | TCP 443, ruta /ws | Cliente que envía clave, versión 13, tramas binarias |
| BadVPN | TCP 7100, 7200, 7300 | UDP encapsulado a través del túnel |

BadVPN de una instalación nueva escucha en 127.0.0.1 en los tres puertos.
El cliente debe usar reenvío SSH autenticado (destino 127.0.0.1:7100,
7200 o 7300 desde la VPS). No expongas el relay sin autenticación.
Si la versión anterior ya escucha públicamente, la actualización de archivos
no lo cambia. Revisa esa exposición y tu cliente antes de reconfigurar;
un cliente que exige la IP pública directamente no es compatible con el
modo loopback. No se garantiza compatibilidad con todas las apps.

El modo legacy usa las mismas cabeceras que el original. El modo RFC6455
requiere un cliente con soporte WebSocket binario y ruta /ws; no habilita
WebSocket plano en 80. Certificado TLS válido y confianza son responsabilidad
del administrador.

## Rendimiento y diagnóstico

- Gateway asíncrono con TCP_NODELAY, keepalive, control de contrapresión y
  sin desconectar a sesiones válidas solo por estar inactivas 300 segundos.
- BadVPN conserva tres puertos y tamaño de buffer anterior; evita prioridad
  realtime que puede impedir arrancar servicios en virtualizaciones.
- BBR se configura únicamente si el kernel lo soporta; no cambia la qdisc
  en vivo, MTU, rutas, buffers globales ni parámetros ajenos.
- Watchdog no reinicia un proceso sano ni activo solo por un puerto faltante.
- La opción 01 verifica servicios activos y configura faltantes; no cambia
  automáticamente el modo de un servicio activo.
- La opción 18 (o kraker gaming) muestra algoritmo de congestión, qdisc,
  sockets, CPU, RAM y una prueba UDP local, sin modificar configuración.
- kraker badvpn --check: comprueba el relay y la propiedad de los tres TCP.
- kraker badvpn --benchmark: cinco muestras locales por puerto, RTT
  mínimo/mediano/máximo, variación media y fallos.
- kraker bbr --status: muestra estado efectivo; --revert restaura el
  algoritmo que el módulo haya guardado previamente.

La prueba del relay NO mide latencia hacia Free Fire ni pérdida de paquetes
del juego. BBR controla TCP; no acelera UDP directamente. El transporte UDP
encapsulado en TCP puede sufrir bloqueo por orden ante pérdida de paquetes.
El ping depende de operador, ubicación de servidor, ruta y congestión.

## Reconfiguración explícita

Solo en una ventana de mantenimiento y tras revisar el cliente:
- BadVPN: kraker badvpn --reconfigure (si la nueva prueba falla, intenta
  restaurar la unidad anterior).
- TLS Python: kraker ssl --auto-python --reconfigure
- TLS Stunnel: kraker ssl --auto-stunnel --reconfigure

Estas acciones sí reinician servicios y pueden cortar partidas. No hay
rollback global de todas las configuraciones; conserva la consola de la VPS.
Las cuentas legadas, reglas y unidades de versiones anteriores permanecen.
Las opciones Anti-MultiLogin / P2P son diagnósticos, no filtros efectivos.
La distribución genera un paquete local, sin modificar Nginx ni ejecutar HTTP.

## Verificación realizada

Bash -n y compilación Python para todo el código, más pruebas automatizadas
de TLS directo, HTTP heredado fragmentado con datos, WebSocket binario,
ping/pong, validación de máscara, cinco conexiones paralelas y diagnóstico
UDP contra un relay simulado. Las pruebas locales utilizan únicamente
loopback y puertos efímeros, sin SSH real, sin BadVPN real y sin VPS.
Consulta tests/RESULTADOS.txt y AUDITORIA.md.
