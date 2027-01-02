# KRAKER MASTER GAMING — Blood experimental

Primera fase de migración a Blood 0.0.30 (pre-alpha). Implementa un ejecutable
nativo de diagnóstico, separado del panel estable v3.3. No sustituye el gateway
SSH/TLS, WebSocket, BadVPN, systemd, la gestión de usuarios ni el instalador.
No cambia BBR, puertos, firewall ni configuración del servidor.

## Probar en Linux x86_64

Necesitas git, curl, tar, sha256sum y Clang 16 o posterior. En Ubuntu con
Clang 16 disponible puedes instalar las dependencias con
`sudo apt install git curl clang-16` y usar `BLOOD_CC=clang-16`.
Se probó la compilación con Clang 19; otras versiones no fueron probadas aquí.
No se requiere root para compilar ni ejecutar el diagnóstico.

```bash
git clone -b blood-experimental https://github.com/underkraker/kraker-master-gaming.git
cd kraker-master-gaming/blood-experimental
bash toolchain.sh
BLOOD_BIN=./.blood-toolchain/blood bash build.sh
./kraker-blood status
./kraker-blood probe
```

Si Clang no está en PATH como `clang`, añade por ejemplo
`BLOOD_CC=clang-16` al mismo comando de build.sh. El compilador se descarga
de la publicación oficial, con versión y SHA256 fijos, dentro de esta carpeta.
También se puede utilizar un Blood 0.0.30 previamente instalado.

## Funciones

- `status`: lee los valores de control de congestión TCP y qdisc predeterminados
  que expone Linux. BBR actúa sobre TCP, no directamente sobre UDP.
- `probe`: realiza cinco rondas por puerto TCP local (7100, 7200, 7300) mediante
  PacketProto y un eco UDP local. Verifica los datos retornados con un token
  aleatorio. Reporta intentos, fallos, RTT y variación entre muestras consecutivas
  exitosas en microsegundos. No mide el ping a un juego real ni la pérdida del
  tráfico de un jugador. Si no está instalado BadVPN, habrá fallos de conexión.
- `stats 5 1000 3000 2000`: calcula métricas con muestras manuales. Salida
  0 si todas las rondas son exitosas, 1 si hay fallos, 2 para argumentos inválidos
  detectados por la CLI.
- `watchdog-sim degraded 0 500`: evalúa una política de recuperación sin
  reiniciar ningún servicio. Estados: disabled, healthy, degraded, down.

## Verificación

`build.sh` ejecuta check, pruebas unitarias en VM y nativas, lint y build.
Se ejecutó también `python3 test_integration.py` con 15 rondas ante un relay
simulado, respuestas TCP fragmentadas, puertos caídos y verificaciones CLI.
**Ejecuta ese simulador únicamente en un entorno aislado sin BadVPN activo**:
ocupa temporalmente los puertos TCP locales 7100, 7200 y 7300.

No se ha probado una instalación completa en una VPS, tráfico de juegos
reales, interoperabilidad con un proceso BadVPN real ni mejoras de latencia.
La herramienta experimental no modifica ni reemplaza el instalador principal.

Blood: https://github.com/anomalyco/blood

## Integración opcional en el menú v3.3

Después de compilar, desde esta carpeta en la VPS:

```bash
bash install-menu.sh --check
sudo bash install-menu.sh
kraker
```

Selecciona **19 — Diagnóstico Blood (nativo)**. También puedes consultar
`kraker blood status` o ejecutar `kraker blood probe` desde cualquier carpeta.
La integración añade una opción al menú, mantiene los módulos existentes y
copia el ejecutable local a /opt/kraker. Requiere el menú v3.3 publicado,
verificado por SHA256. Si el menú está personalizado, se detiene. No instala
servicios ni cambia puertos, usuarios, BBR o firewall.

Para recuperar el menú anterior, ejecuta `sudo bash install-menu.sh --revert`
desde esta carpeta. El respaldo se conserva y el binario no se elimina.
Una futura reinstalación del panel base puede quitar la opción experimental.

Pruebas de la integración: `python3 test_menu.py` después de compilar,
en temporales aislados, comprueba instalación repetida, llamada CLI, opción
19, retorno al menú, restauración y rechazo de cambios desconocidos.
No ejecuta el instalador real sobre /opt/kraker durante la prueba.

## Interfaz GAMING PRO (recomendada)

La interfaz PRO mantiene el núcleo v3.3 y agrupa las 19 opciones con números
consecutivos. Emplea dos columnas en terminales anchos o una en terminales
estrechos. Muestra carga de 1 minuto (no porcentaje de CPU), RAM, control TCP,
qdisc, estado systemd de BadVPN y disponibilidad del ejecutable Blood. Esos
indicadores no sustituyen las pruebas de tráfico.

En la VPS donde ya se compiló Blood:

```bash
cd /root/kraker-master-gaming/blood-experimental
git pull --ff-only origin blood-experimental
bash install-pro.sh
kraker
```

El instalador PRO acepta solo el menú v3.3 publicado, la integración Blood
anterior o el PRO exacto. Utiliza el mismo respaldo original y bloqueo de
instalación; no necesita reiniciar servicios, cambia únicamente los archivos
del menú y, si hace falta, copia el ejecutable de diagnóstico. No sustituye
ninguno de los módulos de conexión. Para revertir: `bash install-pro.sh --revert`.

Nueva numeración:
01 instalación rápida, 02 SSL/WS, 03 BadVPN, 04 Dropbear, 05 firewall,
06 servicios, 07 usuarios, 08 Fail2Ban, 09 TTY, 10 P2P, 11 configurar BBR,
12 estado BBR, 13 diagnóstico Gaming, 14 Blood, 15 Watchdog, 16 diagnóstico
completo, 17 revertir red, 18 preparar paquete, 19 desinstalar.
00 vuelve/actualiza y Q sale. Los comandos de terminal existentes se conservan.

Submenús PRO nuevos: SSL, BadVPN, Blood y Watchdog. Los módulos internos de
usuarios, servicios y otras funciones conservan su interfaz y lógica v3.3.
TTY y P2P siguen siendo diagnósticos, no bloqueadores activos.

Validación: `python3 test_pro.py` después de compilar Blood comprueba las 19
rutas con acciones simuladas, orden de números, anchos 40 y 80 columnas,
cancelaciones, actualización desde las versiones conocidas y reversión en
directorios temporales. No se ha ejecutado la actualización sobre la VPS.

## GAMING PRO Dashboard (diseño opción 2)

Nuevo diseño de terminal con logotipo, recuadros ANSI, estado de siete
componentes, tarjetas de RAM/carga/RTT/usuarios registrados y todas las 19
opciones visibles en el menú (en terminales de poca altura hay que desplazar).
Las etiquetas y marcos se ajustan al ancho. Los submenús SSL, BadVPN, Blood y
Watchdog comparten el diseño enmarcado; los módulos heredados de usuarios y
servicios conservan sus pantallas internas originales.

Instalación en una VPS que ya tiene v3.3 y Blood compilado:

```bash
cd /root/kraker-master-gaming/blood-experimental
git pull --ff-only origin blood-experimental
bash install-dashboard.sh
kraker
```

El instalador acepta el menú v3.3, Blood anterior y GAMING PRO reconocidos
por SHA256; conserva el respaldo del menú v3.3 original. No cambia servicios
ni firewall. Para volver al menú v3.3: `bash install-dashboard.sh --revert`.

Para actualizar la tarjeta de RTT, selecciona 14 > 02 (o 03 > 03) y vuelve
al menú principal. Se registra únicamente la última prueba nativa local
válida, incluidas las pruebas fallidas, en /etc/kraker/blood-last-probe.tsv
con fecha y rondas recibidas. Se muestra el promedio ponderado de las
muestras exitosas; no es latencia a servidores de juegos. Si no existe una
prueba registrada, aparece SIN PRUEBA. El contador de usuarios representa
registros únicos de la base del panel, no conexiones simultáneas.
Los estados de servicios son estados systemd y no garantizan que el tráfico
funcione; para verificarlo usa las pruebas correspondientes.

Validación aislada: `python3 test_dashboard.py` comprueba las 19 rutas y
submenús con servicios simulados, encuadres a 40 y 80 columnas, persistencia
de RTT correcto y de fallos, cancelación, actualización desde versiones
anteriores, rechazo de menús desconocidos y reversión. No se ejecutó el
instalador contra la VPS.

## Instalador único (terminal + Blood + web)

En Ubuntu 24.04 amd64, desde la copia del repositorio:
`bash install-all.sh` instala los componentes con web privada por SSH.
Para HTTPS directo y restringido a la IP pública del cliente:
`bash install-all.sh --direct IP_VPS`. Ver [web/README.md](web/README.md)
para el certificado CA privado y la confianza inicial. Se conservan las
instalaciones reconocidas y no se reprovisionan servicios ya instalados.

### Administración web
`bash web/admin/install-admin.sh` habilita las acciones de administración
a través de un socket local con lista cerrada de operaciones. El instalador
unificado también lo integra. Consulta web/README.md para límites y
pruebas.
