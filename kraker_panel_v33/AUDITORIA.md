# Auditoría de KRAKER MASTER v3.2

Alcance: paquete original de 21 archivos (README + 18 Bash + 2 Python; los
directorios del tar no cuentan como archivos). Revisión del código fuente, sin
ejecutar servicios, sin acceder a la VPS y sin instalar dependencias.
El archivo recibido tenía SHA256:
e9ca4257ee7eed50e5e46bfce4efff8c708a30ff93255e6f502782a59ef24d94

## Hallazgos y cambios por componente

| Componente | Hallazgo | Acción en v3.2 |
|---|---|---|
| install.sh | Descarga HTTP y checksum opcional; sobrescrituras y cron eliminado; aprovisionamiento implícito | Instalación local validada, respaldo privado, staging, lock y aprovisionamiento explícito |
| menu.sh | Root comprobado después del despacho, IP externa automática | Root antes del despacho, etiquetas honestas, IP local |
| common.sh | Firewall doble (UFW + iptables), snapshot global, éxito falso, detección de paquetes por binario | Un solo mecanismo UFW, validación de errores, consultas dpkg, propiedad de puerto por PID, puertos SSH 22/22022 y detectados |
| gateway.py | TLS antiguo por defecto, trabajadores relanzados sin límite, lectura HTTP sin plazo total, fugas de sockets, 101 antes del destino | TLS 1.2+, proceso único, límites y timeout, cierre de sockets, conectar antes del 101 |
| udpgw_check.py | Sin argumentos podía indicar éxito; errores de framing no manejados | Validación de puerto y argumentos, excepción de struct tratada |
| dropbear | Matar procesos ajenos y reiniciar servicios web; verificación por puerto abierto | Abort ante conflictos, respaldo, -w impide root, propiedad del puerto |
| ssl | Matar procesos por PID o nombre, borrar certificados, éxito falso | Solo unidades propias, no borrado de certificados, TLS moderno y comprobación |
| badvpn | Relay públicamente accesible sin autenticación, root, reinicios infinitos | Loopback, usuario dinámico, sandbox básico, límites de arranque; comprobaciones existentes conservadas |
| users | Contraseñas en claro, eliminación de cuentas ajenas, regex sin validación, estado inconsistente | Registro sin password, lock, validación exacta, UID para nuevas cuentas, no borrar legadas, bloqueo vencidas |
| antimulti | TTY no equivale a conexión SSH/IP e iba a matar procesos | Diagnóstico de TTY sin matar sesiones |
| net_tune | Restauración de algoritmo sin validación | Validación de contenido previo; mantiene enfoque limitado a BBR |
| ports | Abre UDP sin necesidad, mezcla motores, activa firewall con SSH alternativo sin proteger | Solo UFW, no activa firewall, incluye 22/22022 y puertos SSH detectados |
| quickstart | Oculta errores y marca parciales como éxito | Falla pronto, muestra errores de cada módulo; BBR opcional |
| watchdog | Puerto ajeno podía parecer sano; reinicios de sesiones, limpieza agresiva de cron/screen | Identidad de puerto, no reiniciar servicio activo degradado, lock y no modificar cron |
| services | Estado de escucha ajeno y watchdog podía reactivar parada manual | Identidad por PID y stop deshabilita servicio |
| security | Sobrescribe jail.local, usa auth.log no garantizado y solo puerto 22 | jail.d propio, backend journal, detecta puertos SSH y valida config |
| torrentblock | FORWARD no cubre relay local; podía borrar reglas ajenas | Diagnóstico de solo lectura, sin falsa promesa de bloqueo |
| installdist | HTTP ejecutado como root, posible ruptura de Nginx, README faltaba al instalar | Paquete local con checksum, sin tocar Nginx |
| diagnose | Mensajes de IP y firewall engañosos, no muestra 22022 | IP local, 22022, sin corrección agresiva |
| uninstall | Borraba estado, cron, unidades por comodín | Archiva código, desactiva solo unidades concretas; conserva estado y reglas |
| README | Afirmaciones históricas contradictorias y recomendaciones HTTP inseguras | Guía nueva y límites explícitos |

## Límites / decisiones de diseño

- Esta es una revisión estática, no una auditoría de seguridad formal. No se verificó
  un VPS, acceso externo, paquetes apt, compilación BadVPN, carga de systemd, UFW,
  clientes reales ni certificados. El hash de la fuente BadVPN proviene del original,
  no fue comprobado contra el repositorio remoto aquí.
- No se ejecuta ningún script operativo en pruebas estáticas. Bash -n analiza sintaxis;
  Python compile analiza los archivos sin importarlos, y tests/check.py verifica
  el inventario y patrones de regresión. ShellCheck no estaba instalado.
- Se conservan la administración del sistema y las cuentas Linux; no se implementó
  aislamiento por usuario, WebSocket RFC 6455, control de IPs concurrentes,
  filtrado P2P efectivo ni autenticación propia de BadVPN.
- No se modifica Nginx ni el sitio anterior; la publicación de paquetes debe hacerse
  por SSH/SFTP o HTTPS. SHA256 sin canal de confianza no autentica el origen.
- La instalación del código no migra unidades ni configuraciones v3.1 existentes.
  Revisa especialmente /etc/systemd/system/kraker-*.service, reglas de UFW y
  restauración previa de iptables, cron, Fail2Ban y BadVPN antes de ejecutar módulos.
- El código de usuarios suprime el campo de contraseña al entrar, pero no puede
  borrar versiones históricas, backups ni registros previos. Rota las credenciales.
- Las cuentas legadas no se borran o bloquean automáticamente por el panel; su
  expiración de Linux sigue aplicando. No se eliminan homes ni sesiones existentes.
- UFW es el único gestor que modifica v3.2. Si el proveedor usa otro firewall,
  configura sus reglas por separado. No se garantiza conectividad externa.
- El cambio de configuración de TLS/Dropbear/BadVPN requiere ventana de mantenimiento;
  una falla puede dejar servicio parcial, no se garantiza rollback global.
- El gateway usa threads y timeouts; no se ha validado carga, rendimiento, half-close
  ni compatibilidad con todos los clientes. No habilites TLS obsoleto para compensar.

## Pruebas

Ejecutar: python3 tests/check.py . (o bash install.sh --check).
La comprobación no inicia servicios ni modifica configuración del host.

---

# Anexo v3.3 GAMING

Conserva las medidas de seguridad de v3.2 y prioriza compatibilidad y estabilidad.
Cambios adicionales:

- Gateway: sustituye los hilos de lectura/escritura que operaban sobre la
  misma sesión TLS por asyncio, con contrapresión, timeout de handshake,
  límite de conexiones activas y destino fijo local. Dispone de passthrough
  TLS y HTTP upgrade heredado; WebSocket binario explícito en /ws.
  No es una implementación WebSocket certificada ni soporta texto/extensiones.
- BadVPN: mantiene configuración de tres puertos. Una ejecución normal
  no reinicia una instancia activa; reconfiguración explícita, comprobación
  de conflictos, respaldo de la unidad e intento de restauración si falla.
  Loopback por defecto requiere reenvío autenticado; no se restablece
  exposición pública sin autenticación. La versión de fuente y hash son
  heredados de v3.1, no se realizó una compilación real.
- BBR: muestra qdisc efectiva y no sobrescribe configuración si BBR ya está
  activo y no hay estado propio. No cambia colas en vivo ni configura valores
  globales agresivos. Si el proveedor no lo permite, informa el fallo.
- Gaming: opción 18 y comando gaming con diagnóstico de CPU/RAM, sockets,
  puertos, BBR y prueba de relay con varias muestras. No mide ping del juego.
- Instalación rápida: conserva instancias activas y falla si su estado no
  es verificable; no reinicia sesiones por defecto.
- SSL: el cambio de modo sobre servicio activo requiere confirmación explícita;
  no se promete restauración automática del modo previo.
- Se mantiene el enfoque conservador de usuarios, firewall, diagnósticos
  Anti-MultiLogin/P2P y paquetes de distribución de v3.2.

Las pruebas de gateway utilizan certificados temporales y un servidor SSH
simulado que responde a datos; la prueba UDP utiliza un relay simulado que
recibe y devuelve PacketProto. No se ejecutó servicio real de VPS, ni se
comprobó conectividad externa, carga sostenida o latencia de juego.
El gateway cancela la otra dirección al cerrar una conexión, no ofrece
semicierre TCP completo. Las pruebas no equivalen a certificación RFC6455.
