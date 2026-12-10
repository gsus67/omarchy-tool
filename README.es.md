# GFA Tool

[English](README.md) · **Español**

Plugin para [Omarchy](https://omarchy.org/) con utilidades del sistema. Añade una entrada de aplicación que
abre una ventana con un módulo por función. La ventana usa los componentes y
colores del tema de Omarchy, así que cambia junto con el tema.

Los botones Instalar y Desinstalar muestran el cambio en curso y avisan al empezar, terminar o
fallar. La vista de discos distingue la instalación terminada de la vista ya
cargada: si Archivos estaba abierto, indica que hay que cerrarlo y volver a
abrirlo. Las sincronizaciones automáticas al arrancar no generan avisos.

El panel, sus módulos, estados y avisos siguen automáticamente el idioma del sistema (`LC_ALL`, `LC_MESSAGES`, `LANG`). Incluye inglés y español; otros idiomas usan inglés como respaldo. Los nombres de discos y periféricos se conservan. Los mensajes de los auxiliares dentro de Windows siguen el idioma de interfaz de Windows; sus nombres de archivo y rutas se mantienen para conservar los accesos existentes.

GFA Tool se llamaba Omarchy Tool hasta la v0.0.50. Los comandos `omarchy-tool`
y `omarchy-tool-app` siguen funcionando como alias hasta la v0.1.0, y el primer
arranque mueve `~/.config/omarchy-tool` y `~/.local/share/omarchy-tool` a
`gfa-tool` y deja un enlace con el nombre antiguo. Las rutas del sistema, el id
del plugin y el nombre del paquete conservan el nombre antiguo.

## Requisitos

- Omarchy con el sistema de plugins de Quickshell (`omarchy plugin`), Arch
  Linux puro con Hyprland o Fedora con Hyprland o KDE Plasma sobre Wayland.
  Sin Omarchy se ocultan **Plugins** y las entradas del menú de Omarchy.
- `jq`, `socat`, `acl` (`setfacl`), `polkit` (`pkexec`) y `udev`, incluidos en
  Omarchy. El paquete de Arch incluye estas dependencias y `hyprpolkitagent`.
  Si polkit indica que falta un agente en una sesión de Hyprland sin Omarchy,
  GFA Tool arranca su servicio de usuario y reintenta una vez. **Iconos de .exe**
  instala `icoutils` si falta y usa `python3` del sistema.
- **Abrir .exe con Proton** instala `umu-launcher` si falta y usa `xdg-mime`,
  `notify-send` y la sesión de usuario de systemd. En Arch necesita el
  repositorio `multilib` habilitado y nunca modifica `pacman.conf`. En Fedora lo
  instala `dnf` y no hay `multilib` que habilitar.
- En Omarchy, los módulos de **Windows** usan la VM instalada desde su menú.
  En Arch puro, instálala desde **Windows › Máquina virtual de Windows**.
- Los cambios en archivos de root piden contraseña con `pkexec`. La primera
  acción que la necesita instala los ayudantes de root en
  `/usr/local/lib/omarchy-tool`. El paquete de Arch los instala desde su árbol
  protegido. El plugin envía sus archivos al instalador en el primer uso y al
  cambiar la versión del manifiesto. Si cambia el contenido sin cambiar la
  versión, la acción se detiene antes de pedir contraseña. Puedes autorizar
  los archivos nuevos con `gfa-tool system-helpers reinstall`.

## Instalar, actualizar y desinstalar

### Omarchy

```bash
omarchy plugin add https://github.com/gsus67/gfa-tool.git --enable
omarchy plugin update io.github.gsus67.omarchy-tool
omarchy plugin remove io.github.gsus67.omarchy-tool
```

El plugin se actualiza solo: comprueba GitHub al arrancar y cada 6 horas, y si
hay versión nueva se actualiza con `omarchy plugin update` y te avisa con una
notificación.

Tu configuración se guarda en `~/.config/gfa-tool/config.json`, fuera del
plugin, así que las actualizaciones no la borran.

El plugin añade una entrada de aplicación **GFA Tool** que abre su ventana
independiente.

### Arch Linux puro (Hyprland)

Este árbol compila la versión **0.0.56**. Clona el repositorio para compilar
e instalar la versión de su rama predeterminada.

```bash
git clone https://github.com/gsus67/gfa-tool.git
cd omarchy-tool/packaging
bash build.sh -si
```

Ejecuta `bash build.sh -si` desde `packaging/` en cualquier checkout que
contenga `packaging/PKGBUILD` y sus fuentes. El script reúne los archivos del
paquete de ese checkout en `omarchy-tool-source.tar` y pasa `-si` a `makepkg`.
Elimina el tar temporal al terminar, incluso si falla la compilación. CI usa
el mismo script.

El paquete deja la herramienta en `/usr/share/omarchy-tool`, añade los comandos
`gfa-tool` y `gfa-tool-app` (y sus nombres antiguos) a tu `PATH` e instala una
entrada de aplicación **GFA Tool**.
Ábrela desde el lanzador de aplicaciones. Al abrirla en una sesión UWSM activa
se inicia el servicio de usuario, incluso si instalaste el paquete después
de iniciar sesión. El servicio aplica los ajustes y vigila los eventos USB
de Windows con la ventana cerrada. También arranca automáticamente en sesiones de
Hyprland que activan `graphical-session.target` y exportan
`HYPRLAND_INSTANCE_SIGNATURE` al gestor de usuario, como hace UWSM. Para
arrancarlo manualmente, ejecuta `systemctl --user start gfa-tool-session.service`.
Si arrancas Hyprland directamente sin ese objetivo, añade
`exec-once = gfa-tool session` a `hyprland.conf` (o su equivalente en Lua).

El paquete incluye Chromium para la consola de Windows y los periféricos del
navegador, Nautilus y sus enlaces para Python para la vista de discos y las
miniaturas de .exe, `pacman-contrib` para limpiar la caché de paquetes, y
`gnome-keyring` y `libsecret` para las credenciales de Escritorio remoto de Windows.
**Red por adaptador** requiere que NetworkManager esté en marcha.
**Abrir .exe con Proton** necesita el repositorio `multilib` para instalar
`umu-launcher` desde la app. Para actualizar, compila la versión nueva del
mismo modo. [Historial de cambios](CHANGELOG.md)

Desinstalar lleva dos pasos, porque pacman no puede limpiar tu carpeta personal:

```bash
systemctl --user stop gfa-tool-session.service
gfa-tool uninstall            # como cada usuario que usó el paquete
sudo pacman -R omarchy-tool
```

Si arrancaste el servicio directamente desde Hyprland, quita su línea de inicio
de tu configuración. Al quitar una instalación se conservan los ajustes que
siga usando el plugin de Omarchy o el paquete. Si ya quitaste el último paquete,
ejecuta la copia del desinstalador desde la sesión del usuario correspondiente:

```bash
bash "${XDG_DATA_HOME:-$HOME/.local/share}/gfa-tool/uninstall.sh"
```

El desinstalador pide una sola contraseña para los cambios del sistema. Si
retiras una versión anterior antes de instalar los ayudantes protegidos,
pueden quedar cambios del sistema y carpetas compartidas con Windows. Reinstala
GFA Tool, ejecuta `gfa-tool system-helpers reinstall` y vuelve a
ejecutar el desinstalador.

### Fedora (vista previa)

Aún no hay un paquete RPM de GFA Tool. Instálalo desde un árbol clonado tras
instalar Quickshell. [Paquete de Quickshell en Fedora](https://packages.fedoraproject.org/pkgs/quickshell/quickshell/)

```
sudo dnf install -y git jq socat acl polkit
git clone https://github.com/gsus67/gfa-tool ~/gfa-tool
cd ~/gfa-tool
bin/gfa-tool integrations   # añade la entrada al lanzador
bin/gfa-tool-app            # abre la ventana
```

Fedora KDE Plasma sobre Wayland tiene soporte básico. El lanzador de
aplicaciones abre una ventana normal de Quickshell con un tamaño inicial
solicitado de 560 × 720. En Plasma se omiten las reglas y los atajos de
Hyprland. `gfa-tool status` indica `kde` en `platform.compositor`.

GFA Tool lee `/etc/os-release` una vez y muestra la distribución junto al título.
En Fedora y sus derivadas instala paquetes con `dnf` y los consulta y quita con
`rpm` (`bin/distro/fedora.sh`; Docker es `moby-engine`). En una distribución
que no conoce, oculta los módulos que instalan paquetes y el panel lo avisa.

**Iconos de .exe** y **Abrir .exe con Proton** se instalan y desinstalan en
Fedora igual que en Arch: `dnf install -y` añade `icoutils` o `umu-launcher` solo
si falta, y `rpm -e` lo quita solo si lo instaló el módulo y ningún otro paquete
lo necesita. Si tus repositorios habilitados no tienen el paquete, el error dice
cuál es; GFA Tool nunca añade repositorios.

## Abrir la app

Abre **GFA Tool** desde el lanzador de aplicaciones o ejecuta
`gfa-tool-app`. Solo abre una ventana: si la abres otra vez sale la misma, y
`gfa-tool-app toggle` la cierra si está abierta. En Omarchy la ventana flota a
560x720. Para un atajo de teclado en
Hyprland puro, añade a `hyprland.conf`:

```ini
bind = SUPER ALT, T, exec, gfa-tool-app toggle
```

Con la configuración de Hyprland en Lua, asigna el mismo comando con la sintaxis
equivalente de la [wiki de Hyprland](https://wiki.hypr.land/). Fuera de Omarchy,
la herramienta nunca edita tu configuración de Hyprland. Actualiza los atajos
y scripts antiguos de `omarchy-shell omarchy-tool toggle` u `omarchy-tool-app toggle`
a `gfa-tool-app toggle`.

## Sin suciedad

- **Desactivar una función** borra todo lo que esa función escribió en el
  sistema. Solo se recuerda tu elección (por ejemplo, qué discos marcaste).
  Proton conserva siempre el prefijo Wine, con los programas y partidas guardadas,
  y todas las copias hechas con **Copias de Proton**.
- **Eliminar el plugin** retira su entrada del shell de Omarchy y deja el
  lanzador y el atajo USB a cargo del paquete si sigue instalado. Si era la
  última instalación, la limpieza también borra sus ajustes y quita los discos
  de la configuración de Windows (pide tu contraseña). El servicio del plugin
  lanza la copia guardada de `bin/uninstall.sh` al descargarse.
- `gfa-tool uninstall` hace esa misma limpieza a mano (ver
  [Línea de comandos](#línea-de-comandos)).

Archivos que el plugin puede escribir fuera de su carpeta, retirados al limpiar
salvo el prefijo Wine, tus copias de Proton, los registros y los runtimes/cachés
gestionados por umu:

- `~/.config/gfa-tool/` (configuración) y `~/.local/share/gfa-tool/`
  (estado y copia del desinstalador), más los enlaces `omarchy-tool` a ellas
- `~/.local/share/applications/gfa-tool.desktop`, más las entradas de IP y
  DNS por adaptador en `~/.config/omarchy/extensions/omarchy-menu.jsonc`
  mientras **Red por adaptador** está activado
- `~/.config/hypr/gfa-tool.lua` y una línea protegida en `hyprland.lua`
  (en Omarchy, la regla de ventana flotante y el atajo **SUPER + ALT + U**)
- Las líneas `/shared2`, `/shared3` y `/dev/bus/usb` en
  `/var/lib/omarchy/windows/docker-compose.yml`
- `/etc/udev/rules.d/70-omarchy-tool-webhid.rules`
- `/var/lib/omarchy-tool/ssh-port` y la única regla de cortafuegos que añadió
  **Puerto SSH** (marcada `gfa-tool-ssh` en ufw y nftables), mientras está abierto
- `/usr/local/bin/omarchy-tool-exe-thumbnailer` y
  `~/.local/share/thumbnailers/omarchy-tool-exe.thumbnailer`
- `~/.local/share/applications/omarchy-tool-run-exe.desktop` y los valores MIME
  de Windows en los `mimeapps.list` del usuario (se restauran los anteriores)
- Una versión de GE-Proton en los directorios de compatibilidad de umu, retirada
  solo si la descargó el módulo; las versiones anteriores se conservan
- `~/.local/share/umu/default/` (prefijo Wine, **siempre se conserva**) y
  `~/.cache/run-exe.log`, `~/.cache/omarchy-tool-proton-prepare.log` (registros, conservados)
- Los auxiliares en la carpeta `Omarchy Tool` de Shared en Windows (si aún hay
  letras asignadas, **Quitar discos** se conserva y se borra al ejecutarlo)

## Módulos

### Discos en mosaicos

Instala esta función para abrir Archivos en **Este equipo**, con los discos en mosaicos,
barra de ocupación y espacio libre y total. Al abrir un disco navegas normalmente
en Nautilus; las carpetas abiertas por su ruta mantienen su destino.

Requiere Nautilus 50/51, `nautilus-python`, GTK4 y libadwaita, incluidos como
dependencias del paquete de Arch. Después de activar,
cierra las ventanas de Archivos y vuelve a abrirlo. No pide contraseña, instala
paquetes ni interrumpe operaciones de archivos. Al desactivar o desinstalar se
retiran la extensión y el acceso añadido, conservando marcadores y cambios del
usuario. La integración depende de estructuras internas de Nautilus; detalles,
huella y pruebas en [Discos en mosaicos](docs/DISK_TILES.md).

### Máquina virtual de Windows en Arch puro

Abre **Windows › Máquina virtual de Windows**, elige RAM, núcleos y tamaño de
disco y pulsa **Instalar**. Necesitas un equipo x86-64 con KVM y `/dev/net/tun`.
El panel muestra el espacio libre y reserva 10 GiB más para la descarga.
El disco de la VM se guarda en `/var/lib/omarchy-tool/windows/storage`. El botón
**Instalar** instala `docker`, `docker-compose`, `nftables` y `freerdp` si faltan, con autorización de
polkit. Las acciones de Docker usan `pkexec`. Si existe una instalación de
Windows de Omarchy, se rechaza la instalación.

Abre la consola local en `http://127.0.0.1:8006/` y completa la instalación de
Windows. Elige Windows 11 Pro, Education o Enterprise para usar Escritorio
remoto. Windows Home carece de servidor de Escritorio remoto. Crea tu cuenta
y contraseña dentro de la VM. Si el instalador no
detecta el disco o la red, busca `$WinPEDriver$\vioscsi` o `$WinPEDriver$\NetKVM`
en la unidad de instalación auxiliar y carga el controlador correspondiente.
Activa **Escritorio remoto** con autenticación a nivel de red (NLA) en Windows.
Conéctate desde el panel o ejecuta `gfa-tool windows-vm rdp USUARIO` en un
terminal. La herramienta guarda la contraseña de RDP en el llavero cuando una
sesión activa termina correctamente, incluso sin un evento de cierre de ventana.
Si aparece un diálogo para crear o desbloquear el llavero, sigue sus indicaciones.
La herramienta avisa si no puede guardar la contraseña.
Si no hay llavero, escríbela en cada conexión. La instalación y RDP evitan
guardar la contraseña de Windows en Compose, los argumentos de comandos o los
archivos de estado de GFA Tool.

Elige **Windows** en el menú de aplicaciones o **Abrir Windows** en el panel.
Durante la instalación inicial se abre la consola del navegador y la VM sigue
encendida. Al terminar, pulsa una vez **Conectar por RDP** en GFA Tool para
guardar las credenciales de esta instalación. Dockur registra el arranque
completado al apagar el contenedor. Hasta entonces, el lanzador usa las
credenciales guardadas si Escritorio remoto responde a una negociación breve.
Una vez registrado el arranque, el lanzador inicia la VM si hace falta y espera
a Escritorio remoto. Al cerrar la ventana de Escritorio remoto conectada, el
lanzador apaga la VM. Si reinicias Windows, cierras sesión o te desconectas desde
Windows, el lanzador deja la VM encendida. Si falla la conexión, el cliente se
cierra por un fallo o cancelas, el lanzador omite el apagado automático y ofrece
la consola del navegador.
Para dejar la VM encendida al cerrar Escritorio remoto, ejecuta
`gfa-tool windows-vm launch --keep-alive`. Usa `gfa-tool windows-vm
launch --no-rdp` para iniciar solo la VM. En instalaciones existentes,
`gfa-tool apply` actualiza la entrada del menú.

La consola en `127.0.0.1:8006` usa una regla de nftables que solo permite el
UID de Linux del propietario de la VM y el de root. La regla cubre también el
acceso directo a noVNC y a VNC en el puente Docker de la VM, por IPv4 e IPv6.
Una unidad de systemd carga la regla al arrancar el equipo. El reinicio
automático de Docker está desactivado y el contenedor se niega a iniciar
Windows si la regla aún no se ha cargado en el arranque actual. Al abrir una
VM anterior desde GFA Tool, se recrean su contenedor y su puente con esta
protección y se conservan el disco y los archivos compartidos. La regla reserva
el puerto TCP local 8006 mientras la VM esté instalada. Otras cuentas locales
pueden acceder a RDP en el puerto 3389 TCP y UDP, donde se exigen credenciales
de Windows. La protección confía en los programas del propietario y los
administradores con acceso a root o Docker. Los administradores deben conservar
la tabla nftables de la VM al recargar el cortafuegos. Al desinstalar la VM se
retiran su tabla y su unidad de arranque.
Las instalaciones anteriores requieren `nftables` antes de la migración.

La carpeta Shared de la VM es un directorio privado de tu cuenta. La instalación
crea un enlace `~/Windows` si la ruta está libre y respeta un archivo o
directorio que ya exista. En la VM, abre `\\host.lan\Data` en el Explorador de
archivos. Dockur publica la carpeta mediante SMB para invitados en la red privada
de la VM. Windows puede bloquear este acceso por defecto. Si necesitas la carpeta,
habilita el acceso para invitados solo dentro de esta VM. [Ajustes y riesgos de SMB para invitados según Microsoft](https://learn.microsoft.com/es-es/windows-server/storage/file-server/enable-insecure-guest-logons-smb2-and-smb3)

Después de instalar aparecen **Discos en Windows** y **Periféricos en Windows**.
Usa el panel para devolver periféricos USB a Linux.

**Desinstalar** en la página de la VM la apaga y permite conservar el disco o
confirmar su borrado. En ambos casos se conservan los archivos compartidos.
En un terminal usa `gfa-tool windows-vm remove --keep-data` o elige
explícitamente `--delete-data`. Al desinstalar GFA Tool también se retira
la VM y se conserva el disco por defecto fuera del terminal. Usa
`gfa-tool uninstall --delete-vm-data` para borrarlo explícitamente.
Los paquetes se mantienen por defecto. Una vez retirada la VM, el comando
`gfa-tool windows-vm packages-remove --owned` quita solo los paquetes de
la VM que instaló GFA Tool.

### Discos en Windows

Comparte discos con la VM de Windows igual que Omarchy
comparte `~/Windows`: como carpetas de red en `\\host.lan` (`Data2` y `Data3`,
junto a la `Data` de Omarchy). En Windows les puedes poner letra con *Conectar
unidad de red*. Marca un disco montado directamente en `/mnt`, `/media` o
`/run/media/<usuario>`, o indica la ruta de tu carpeta personal entera en
`/home`. Windows puede modificar el contenido de la carpeta personal
compartida. La ruta debe ser un directorio real con padres de root sin escritura
para el grupo ni para otros usuarios. Se admiten espacios y caracteres
imprimibles UTF-8. Se rechazan comillas dobles, barras invertidas, dos puntos,
comas, almohadillas, signos de dólar y caracteres de control.

Si GFA Tool gestiona la VM en Arch sin Omarchy, cada carpeta compartida
extra debe contener al menos un archivo o directorio antes de arrancar Windows.
Si un disco está vacío, añade un archivo desde Linux o desmárcalo en
**Discos en Windows**.

Si la VM conserva carpetas inseguras de una versión anterior, GFA Tool
avisa al iniciar sesión y pide tu contraseña para retirarlas. Las entradas
guardadas siguen visibles en el panel para que puedas quitarlas o elegir una
ruta compatible.
Si un disco compartido está ausente o desmontado, Tool conserva tu selección.
Solo retira el montaje en Docker al aplicar la configuración (al iniciar sesión
o mediante una acción de Tool) o antes de arrancar la VM desde la consola de
Tool. Para ello puede pedirte la contraseña. Si desconectas el disco después de
la última aplicación y abres Windows con el lanzador de Omarchy, o si cancelas
la solicitud de contraseña para retirar el montaje, Docker aún puede compartir
el directorio local del punto de montaje. Tras volver a montar el disco, aplica
de nuevo la configuración para restaurar el montaje retirado. Volver a montar
el disco por sí solo no aplica la configuración.

**Máximo 2 discos activados a la vez**, porque la imagen de Windows solo sirve
dos carpetas extra (`Data2` y `Data3`). Para usar otro, desmarca uno primero.

**Letras:** Omarchy pone `Z:` a su carpeta Shared una sola vez, al instalar
Windows. Para tus discos eliges la letra en el panel (por defecto `X:` e `Y:`)
y el plugin deja en Shared › **Omarchy Tool › Discos** el archivo **Activar discos**,
que hace lo mismo que hizo Omarchy (`net use X: \\host.lan\Data2
/persistent:yes` y un acceso en el escritorio), y además pone a cada unidad el nombre del disco en *Este equipo* (por ejemplo "Datos (X:)"). Se abre una vez dentro de
Windows; si cambias letras o discos, se vuelve a abrir. **Quitar discos** lo
deshace y, si el plugin está apagado o eliminado, se borra a sí mismo.

Cómo funciona: la imagen `dockurr/windows` que usa Omarchy sirve `/shared2` y
`/shared3` si existen. El plugin añade esas dos líneas a la configuración de la
VM (`/var/lib/omarchy/windows/docker-compose.yml`, de root) con
`bin/compose-edit.sh` vía `pkexec`, así que cada cambio pide tu contraseña y
se ve al volver a abrir Windows. Ese script solo toca esas dos líneas y valida
las rutas. Si reinstalas Windows desde Omarchy, el plugin vuelve a ponerlas.

Al ser carpetas de red, algunos instaladores muy estrictos pueden negarse a
instalar en ellas.

### Periféricos en Windows

Pasa dispositivos USB a la VM de Windows para usar apps que solo
existen en Windows (por ejemplo **Glorious CORE** con un ratón Glorious Model
O 2). Windows los ve como si estuvieran enchufados a él; **mientras estén en
Windows, Linux no los tiene** (un USB solo puede estar en un sistema a la vez).
Máximo 4 dispositivos.

- **Instalar** prepara Windows: la VM recibe acceso a los
  USB (`/dev/bus/usb` en `devices`, como documenta `dockurr/windows`), escrito
  por el mismo `bin/compose-edit.sh` que los discos con `pkexec`. Se nota la
  próxima vez que abras Windows.
- **El interruptor de cada dispositivo** significa "en Windows": con Windows
  abierto pasa al momento, y si no, en cuanto lo abras (lo vigila el servicio de
  sesión). Apagado, vuelve a Linux al momento. Usa el monitor de
  QEMU de la VM (`bin/usb-live.sh`, con `pkexec`).
- **Sin ratón:** **SUPER + ALT + U** devuelve todo a Linux y apaga esos
  interruptores, aunque la ventana de Windows tenga el teclado (atajo con
  `dont_inhibit`, en `~/.config/hypr/gfa-tool.lua`, que `hyprland.lua` carga
  con una línea protegida). Dentro de Windows, **Shared › Omarchy Tool ›
  Periféricos › Devolver periféricos a Linux** hace lo mismo. Al pasar algo a
  Windows, una notificación te recuerda las dos formas.

Ojo con el cursor: Omarchy muestra Windows como **sesión remota**; un ratón
pasado por USB mueve el cursor de la pantalla "física" de la VM, no el de esa
sesión. Para verlo, cierra la ventana de Windows y usa **Abrir Windows con mi
ratón**: arranca Windows sin la ventana remota (`omarchy-windows-vm launch
--keep-alive` con un `xfreerdp3` vacío delante en el `PATH`) y abre su pantalla
propia (el noVNC de `dockurr/windows` en `127.0.0.1:8006`) como web app; ahí
entras con tu contraseña de Windows y el cursor del ratón pasado sí se ve. Al
terminar: **SUPER + ALT + U** y **Apagar Windows**.

### Periféricos en navegador

Deja que el navegador hable con los dispositivos USB que marques (WebHID), para
configuradores web como **CORSAIR Web Hub**. Sin esto, Chromium ve el
dispositivo pero al darle a conectar no pasa nada, porque en Linux esos
dispositivos solo los puede usar root.

El plugin escribe una regla en `/etc/udev/rules.d/70-omarchy-tool-webhid.rules`
(con `bin/udev-webhid.sh` vía `pkexec`, así que pide tu contraseña) que da
acceso solo a la sesión con la que has entrado. Al desmarcar un dispositivo,
desactivar la función o quitar el plugin, la regla se borra y el acceso ya dado
se retira al momento.

Ojo: con acceso, cualquier programa de tu sesión puede hablar con ese
dispositivo (en un teclado, también leer lo que escribes). Añade los dispositivos
que quieras configurar y retira el acceso al terminar.

### Pestañas

El panel abre en **Sistema**. **VM de Windows**
contiene los módulos disponibles de Windows y se oculta si no hay ninguno.
Pulsa una pestaña o usa **←** y **→** mientras se muestra la lista. **Tab** y
**Mayús+Tab** siguen el orden de foco habitual. Pulsa el nombre de un módulo
para abrir su página. La flecha de vuelta, **Esc** y el botón Atrás del ratón
vuelven a su pestaña. En la lista, el botón Atrás del ratón no hace nada.

Usa **Instalar** o **Desinstalar** en las funciones que añaden componentes al
sistema.

### Iconos de .exe

En la pestaña **Sistema**, hace que Archivos (Nautilus) muestre el icono propio
de cada programa de Windows. Al activar, instala `icoutils` si falta y copia
`bin/exe-thumbnailer`, versionado en el plugin, a
`/usr/local/bin/omarchy-tool-exe-thumbnailer`, de root y con permisos 0755.
Nautilus ejecuta los generadores de miniaturas en una caja de bubblewrap que
solo ve directorios del sistema: una copia bajo tu carpeta personal no funciona.
El registro `~/.local/share/thumbnailers/omarchy-tool-exe.thumbnailer` admite
los tipos MIME de ejecutables EXE, MSI y DLL. Con `python3` del sistema, solo
borra los fallos de miniaturas de GNOME cuyo `Thumb::URI` termina en `.exe`,
`.msi` o `.dll` (sin distinguir mayúsculas), para que Archivos vuelva a probar.
Las demás miniaturas se conservan.

`bin/exe-icons.sh` hace la instalación con una sola petición de contraseña por
`pkexec`, y la retirada con otra. Si la copia de root ya tiene el mismo contenido,
aplicar no pide contraseña; el registro de usuario se puede reparar sin pedirla.
Adopta la instalación manual `/usr/local/bin/exe-thumbnailer` junto con
`~/.local/share/thumbnailers/exe.thumbnailer` solo si ambos coinciden exactamente
con los originales: borra ambos en la misma ejecución privilegiada antes de
registrar el sustituto. Desactivar o desinstalar quita los archivos y el estado
del módulo, e `icoutils` solo si lo instaló el módulo. Tool conserva los paquetes
que ya estaban instalados o de los que depende otro paquete. Lo mismo se aplica
a `umu-launcher` al retirar el módulo de Proton o desinstalar Tool.

### Abrir .exe con Proton

En la pestaña **Sistema**, abre programas de Windows (`.exe`/`.msi`) con doble
clic para ejecutarlos con GE-Proton mediante `umu-run`. Al activar, instala
`umu-launcher` en una sola petición de `pkexec` solo si falta, con
`pacman -S --needed --noconfirm umu-launcher` en Arch o
`dnf install -y umu-launcher` en Fedora. En Arch, si `multilib` está
deshabilitado, muestra un error sin modificar `pacman.conf`. Un paquete previo
nunca se elimina.

El `bin/run-exe.sh` versionado se instala como ejecutable del usuario en
`~/.local/share/gfa-tool/exe-proton/run-exe`. Tras actualizar, reaplica el
módulo activado con `gfa-tool exe-proton apply` para renovar el runner.
El manejador oculto `omarchy-tool-run-exe.desktop` pasa a ser predeterminado
para los cinco tipos MIME de ejecutables/instaladores Windows. Se guarda una
sola vez el valor anterior de cada uno; al desactivar/desinstalar se restaura,
o se quita si estaba vacío. Adopta el `~/.local/bin/run-exe` original exacto
(SHA-256) junto con `~/.local/share/applications/run-exe.desktop` si su Exec
apunta a ese script: borra ambos archivos manuales y deja un solo manejador.
Al desactivar no restaura un manejador manual borrado; conserva las
instalaciones manuales modificadas.

La preparación usa una unidad separada de systemd de usuario: el panel no
espera a la descarga ni a inicializar el prefijo. Avisa «Preparando GE-Proton…»
y después «Listo: ya puedes abrir .exe con doble clic», o indica el fallo.
Usa el propio mecanismo de umu, `PROTONPATH=GE-Proton umu-run wineboot -u`,
y lo omite si GE-Proton ya existe en `~/.local/share/umu/compatibilitytools` o
`~/.local/share/Steam/compatibilitytools.d`. Solo registra para eliminar las
versiones que descarga el módulo; al desactivar detiene primero la preparación.
Los archivos de runtime/caché de umu siguen gestionados por umu.

El runner usa `msiexec /i` para MSI y avisa al arrancar y al fallar. Cada
lanzamiento deja un registro privado (carpeta `700`, archivo `600`) en
`~/.cache/run-exe/`. El nombre incluye la fecha y hora, un nombre de programa
saneado de hasta 64 caracteres, el PID y un sufijo único. El registro contiene
la fecha, la ruta del programa, el comando, su salida, el código de salida y la
duración en segundos. `~/.cache/run-exe.log` apunta al último lanzamiento y el
aviso de fallo muestra la ruta de su registro. Se conservan los 30 registros más
recientes y se respetan los que están en uso hasta que termine el programa.
Los programas se abren aunque la caché no esté disponible. La preparación escribe en
`~/.cache/omarchy-tool-proton-prepare.log`. Su prefijo predeterminado es
`~/.local/share/umu/default` (`GAMEID=umu-default`), igual que la instalación
manual. El runner respeta `WINEPREFIX`, `GAMEID` y `PROTONPATH`.
**Desactivar o desinstalar nunca borra ese prefijo ni sus juegos/partidas.**
Si quieres borrarlos, elimina tú `~/.local/share/umu/default`.
Se respetan las rutas XDG de datos/caché y `UMU_FOLDERS_PATH` de umu.

### Copias de Proton

Una entrada propia en la pestaña **Sistema**. Su interruptor es la copia automática;
un clic en su nombre abre la página. Copia a un archivo lo
que los programas de Windows guardan en el prefijo de Proton, y lo restaura después.
Funciona con **Abrir .exe con Proton** desactivado, siempre que el prefijo exista.

- **Qué se copia:** `Documents`, `Saved Games` y `AppData/{Local,LocalLow,Roaming}`
  dentro de `drive_c/users/steamuser`, sin `AppData/Local/{dxvk,Temp,Microsoft,Programs,openvr}`
  ni `AppData/Roaming/Microsoft`. Los enlaces nunca se siguen. Los juegos abiertos
  desde Steam usan su propio prefijo y no se incluyen.
- **Verlo antes:** la página lista lo que **Guardar** incluirá. **Ver** lista lo que
  contiene una copia, y solo entonces ofrece **Cargar**.
- **Cargar** sobrescribe lo que está en la copia y deja lo demás, así que una ranura
  creada después de la copia sigue ahí. Antes hace una copia `antes-de-cargar-…`, y
  no carga si esa copia falla. Una copia con rutas inseguras, enlaces o daños se
  rechaza entera antes de cambiar nada.
- **Con Proton abierto** (un `wineserver` en marcha) no se puede guardar ni cargar.
- **Dónde:** `<carpeta>/Partidas Proton/`, con `~/Documents` como carpeta por defecto.
  La carpeta elegida debe existir y estar fuera del prefijo. Si más tarde falta su
  subcarpeta `Partidas Proton`, o su disco está en `/etc/fstab` y no está montado, la
  copia falla en vez de escribir en el disco del sistema. Se rechaza una carpeta que
  se borraría al desinstalar. Las copias son privadas
  (`0700`/`0600`); los discos sin permisos Unix, como NTFS, no pueden garantizarlo,
  y un disco compartido con la VM de Windows las deja visibles allí. `AppData` puede
  contener sesiones de programas.
- **Copia automática al encender:** el interruptor de la entrada en la pestaña Sistema, apagado
  hasta que lo actives. Necesita una carpeta elegida: sin ella, al activarlo sale un
  aviso en rojo y sigue apagado. Entra en la entrada, pulsa **Aplicar** y actívalo. Se hace una vez al
  iniciar el shell de Omarchy, desde el paso de arranque que el plugin ya tiene: sin
  servicios, temporizadores ni procesos en segundo plano. Crea `automatica-…` solo
  si algo cambió, se omite con Proton abierto y avisa si falta el disco. Se conservan
  las 5 automáticas más recientes; las manuales y las `antes-de-cargar` nunca se
  borran. **La última sesión no tiene copia hasta el siguiente encendido, así que
  usa Guardar antes de reinstalar.**

Desactivar o desinstalar nunca toca una copia.

### Limpieza

Una entrada propia en la pestaña **Sistema**, sin interruptor: nada queda activado ni
corre en segundo plano. Los tamaños se calculan al abrir la página, como espacio
real ocupado. Una fila sin nada que limpiar, o cuya herramienta no esté, no se
muestra. Cada **Limpiar** dice antes qué se va y cuánto, y pide confirmar. Una
notificación informa de lo liberado y lo omitido.

| Fila | Qué se borra | Qué te protege |
|---|---|---|
| Temporales (en RAM) | Tus entradas de `/tmp` | Solo sin nada abierto dentro y sin cambios en 24 horas; los archivos de bloqueo se quedan |
| Caché de programas | Las carpetas de `~/.cache` que marcaste | Una carpeta en uso, o con un socket o tubería dentro, se omite y se nombra |
| Paquetes de pacman | `paccache -rk3` | Conserva 3 versiones de cada paquete; pide contraseña |
| Paquetes huérfanos | `pacman -Rns` de los huérfanos actuales | Lista antes todo lo que se va, dependencias incluidas; pide contraseña |
| Volcados de fallos | Archivos de `/var/lib/systemd/coredump` | Avisa que se pierde el diagnóstico; pide contraseña |
| Journal | `journalctl --rotate --vacuum-size=50M` | Borra archivos enteros, desde el más antiguo, hasta quedar bajo 50 MB, lo que puede dejar mucho menos historial; pide contraseña |

**Elegir** abre la caché con un interruptor por programa de 100 MB o más, y **Otras**
para los menores, cada uno con lo que cuesta borrarlo. Las marcas se recuerdan en tu
configuración, y una carpeta nueva empieza sin marcar. El **Limpiar** de afuera borra
lo marcado, y no está disponible si no hay nada marcado. Los archivos sueltos de
`~/.cache`, como los registros de Proton, se quedan.

«En uso» significa abierto, en ejecución o como carpeta de trabajo de uno de tus
procesos, o con un disco montado dentro, y un proceso tuyo que no se pueda leer cuenta
como que usa todo, salvo `systemd` y `(sd-pam)` de tu sesión. Los procesos de otros
usuarios y los que protege el kernel (un `/proc/<pid>` de root) no se pueden comprobar:
los temporales tienen las 24 horas como margen, la caché no. Los enlaces nunca se
siguen y nunca se entra en otro disco. Nada del plugin corre como root: la
contraseña solo autoriza esos comandos del sistema con argumentos fijos, y los nombres
de paquetes salen de `pacman` en ese momento, nunca de la página. Limpiar no impide
que los archivos vuelvan: si un programa sigue dejándolos en `/tmp`, debe arreglarlo
ese programa.

### Red por adaptador

En la pestaña **Sistema**, permite elegir el adaptador (cable o Wi-Fi) al cambiar
su IP o sus DNS desde el menú de Omarchy:

- **Setup › Network › IP** › *adaptador*: **DHCP** vuelve a recibir la dirección
  y la puerta de enlace del router; **Custom** abre un terminal flotante que
  pide la dirección con su prefijo (`192.168.1.20/24`) y la puerta de enlace,
  y Enter deja el valor actual que se muestra entre corchetes.
- **Setup › Network › DNS** › *adaptador*: **DHCP**, **Cloudflare**, **Google** o
  **Custom** (servidores separados por espacios, IPv4 o IPv6) solo para ese
  adaptador. Las cuatro opciones propias de Omarchy siguen encima y valen para
  todos los adaptadores.

Hay una entrada por adaptador de cable o Wi-Fi, visible solo mientras está
conectado: los ajustes son de la conexión activa en él (en Wi-Fi, la red a la
que estás conectado). Una ✓ marca lo elegido. Antes se comprueba todo (IPv4
válida, prefijo 1–32, puerta de enlace en la misma red, sin dirección de red
ni de broadcast, servidores DNS válidos); si algo falla no cambia nada.

Los cambios se hacen con `nmcli` como el usuario de la sesión: NetworkManager
ya deja que una sesión local cambie las conexiones, así que no pide contraseña
ni hay que instalar nada. Los errores desde el menú salen como notificación.

La opción de DNS de Omarchy para todos los adaptadores (Cloudflare, Google o
Custom) es un ajuste global de NetworkManager que manda sobre los de cada
adaptador, así que los DNS por adaptador se rechazan con un aviso hasta que el
DNS de Omarchy vuelva a **DHCP**.

Con una IP fija el router ya no da DNS. Si el adaptador no tiene DNS propios,
la IP **Custom** conserva los servidores que se usan en ese momento, y **DHCP**
quita después exactamente esos, salvo que hayan cambiado entretanto. Con IP
fija, los DNS **DHCP** se rechazan porque el router no daría ninguno.

La página del módulo muestra cada adaptador con su IP y sus DNS y, con IP fija,
un botón **Volver a DHCP**. Desactivar el módulo o desinstalar quita las
entradas del menú y la copia del script en `~/.local/share/gfa-tool/`; la
red se queda con lo último que se eligió.

### Puerto SSH

En la pestaña **Sistema**, deja que otros equipos entren en este por SSH.
**Abrir** pide confirmación primero (cualquier equipo que llegue a este podrá
intentar conectarse, también desde Internet si el router redirige el puerto) y
después tu contraseña. Arranca y activa el servidor SSH y deja pasar un puerto
TCP (el 22 salvo que escribas otro) por el cortafuegos que esté en marcha:
firewalld en Fedora, ufw o nftables en Arch. Añade una sola regla para ese
puerto, y ninguna si el puerto ya pasaba; nunca apaga el cortafuegos. El
puerto debe ser uno en el que escuche `sshd` (`Port` en `/etc/ssh/sshd_config`).

**Cerrar** deshace solo lo que cambió **Abrir**, según el registro de
`/var/lib/omarchy-tool/ssh-port`: la regla que añadió, y sshd solo si Abrir lo
arrancó o lo activó. SSH abierto fuera de GFA Tool se queda abierto.

La página muestra el estado real: sshd en marcha, algo escuchando en el puerto
y el cortafuegos dejándolo pasar. firewalld responde a cualquier usuario; ufw
y nftables solo a root, así que con ellos la página se fía del registro, y
detecta cuando nftables recarga sus reglas (un reinicio) y pierde la regla.
Instala antes `openssh` (Arch) u `openssh-server` (Fedora).

### Plugins

Activa y desactiva desde el panel tus plugins de Omarchy instalados, con un
interruptor para cada uno. La lista sale de `omarchy plugin list`, así que los
plugins que añadas después aparecen solos; los plugins integrados de Omarchy y
el propio GFA Tool no salen. Usa el propio `omarchy plugin enable|disable`
de Omarchy: no pide contraseña y no escribe nada fuera de la configuración del
plugin. Al desactivar un icono de la barra se recuerda su sitio (sección y
posición) y vuelve ahí al activarlo. No cambia nada por sí mismo, así que en la
lista del panel no tiene interruptor propio. Un plugin de barra completa sale
sin interruptor: Omarchy no permite apagar una barra, solo cambiarla con
`omarchy bar use`.

## Línea de comandos

El panel solo llama a `bin/gfa-tool`, que también se puede usar a mano. El
paquete de Arch lo pone en el `PATH`. Como plugin de Omarchy (o en una copia
del repositorio) no está; crea antes un alias:

```bash
alias gfa-tool=~/.config/omarchy/plugins/io.github.gsus67.omarchy-tool/bin/gfa-tool
gfa-tool status                          # estado de todos los módulos (JSON)
gfa-tool uninstall                       # limpia integraciones y ajustes sin compartir
gfa-tool self-update                     # actualiza ya si hay versión nueva
gfa-tool windows-disks enable|disable
gfa-tool windows-disks add /mnt/datos [Nombre]
gfa-tool windows-disks remove /mnt/datos
gfa-tool windows-disks letter /mnt/datos X   # o "next"
gfa-tool web-devices enable|disable
gfa-tool web-devices add 1b1c:2b0d            # vendor:product (lsusb)
gfa-tool web-devices remove 1b1c:2b0d
gfa-tool exe-icons enable|disable
gfa-tool exe-proton enable|disable
gfa-tool exe-proton saves-list                # JSON: lo que tendría una copia, y las copias
gfa-tool exe-proton saves-preview NOMBRE      # JSON: lo que contiene una copia
gfa-tool exe-proton saves-save
gfa-tool exe-proton saves-load NOMBRE
gfa-tool exe-proton saves-folder /mnt/datos   # "" vuelve a la carpeta por defecto y apaga la copia automática
gfa-tool proton-saves enable|disable          # la copia automática; necesita carpeta elegida
gfa-tool cleanup list                         # JSON: qué se puede limpiar
gfa-tool cleanup cache-mark '["uv"]' on|off
gfa-tool cleanup clean tmp|paccache|coredumps|journal
gfa-tool cleanup clean cache '["uv"]'         # solo carpetas ya marcadas
gfa-tool cleanup clean orphans REVISIÓN       # la revisión de cleanup list
gfa-tool network-ip enable|disable
gfa-tool network-ip dhcp enp6s0              # adaptador a DHCP
gfa-tool ssh-port open [2222]                # arranca sshd y abre el puerto (22 por defecto)
gfa-tool ssh-port close                      # deshace solo lo que hizo open
gfa-tool usb-windows enable|disable
gfa-tool usb-windows add 093a:822a            # vendor:product (lsusb)
gfa-tool usb-windows remove 093a:822a
gfa-tool usb-windows move linux|windows 093a:822a  # con Windows abierto
gfa-tool usb-windows move linux --all            # lo mismo que SUPER+ALT+U
gfa-tool plugins on|off io.github.gsus67.omarchy-taskbar
```

## Añadir un módulo

1. `bin/modules/<nombre>.sh` con funciones `<nombre>_<acción>`. Debe tener
   `<nombre>_enable`, `<nombre>_disable`, `<nombre>_status` (JSON con
   `enabled`) y `<nombre>_apply`. Si el módulo está desactivado, `apply` debe
   borrar todo lo que escribió. El módulo de Proton conserva la configuración
   parcial si la instalación quedó incompleta, hasta que el usuario vuelva a
   pulsar **Instalar** o desactive explícitamente el módulo. Si un módulo toca
   algo fuera de su carpeta, añade su limpieza a `bin/uninstall.sh`.
2. `modules/<Nombre>.qml`: la página del módulo. Recibe `status` y llama a
   `tool.run([...])`.
3. Añádelo a la lista `modules` de `ToolPanel.qml`. Usa `tab: "omarchy"` o
   `tab: "windows"` y colócalo en el orden de aparición de esa pestaña. El
   panel muestra el nombre del módulo y su control, si lo tiene.

## Pruebas

```bash
bash tests/run.sh
bash tests/i18n.sh
omarchy plugin validate .
```
