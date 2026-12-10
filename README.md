# GFA Tool

**English** · [Español](README.es.md)

A plugin for [Omarchy](https://omarchy.org/) with system utilities. It adds an
application launcher that opens a window with
one module per feature. The window uses Omarchy's theme components and colors,
so it changes with your theme.

Install and Uninstall buttons show work in progress and notify when a change
starts, finishes or fails. Disk tiles distinguishes installed files from a loaded view: if Files
was already running, it asks you to close and reopen it. Automatic startup
sync does not generate notifications.

![GFA Tool panel, System tab](preview.png)

GFA Tool was called Omarchy Tool until v0.0.50. The `omarchy-tool` and
`omarchy-tool-app` commands still work as aliases until v0.1.0, and the first
run moves `~/.config/omarchy-tool` and `~/.local/share/omarchy-tool` to
`gfa-tool`, leaving a link with the old name. System paths, the plugin id and
the package name keep the old name.

The panel, its modules, states and notifications follow the system language
(`LC_ALL`, `LC_MESSAGES`, `LANG`). English and Spanish are included; other
languages fall back to English. Disk and device names are kept as they are. The
helpers inside Windows follow the Windows UI language; their file names and
paths stay the same so existing shortcuts keep working.

## Requirements

- Omarchy with the Quickshell shell plugin system (`omarchy plugin`), plain
  Arch Linux with Hyprland, or Fedora with Hyprland or KDE Plasma on Wayland.
  Without Omarchy, **Plugins** and Omarchy's menu entries are hidden.
- `jq`, `socat`, `acl` (`setfacl`), `polkit` (`pkexec`) and `udev`, all part of
  a standard Omarchy install. The Arch package includes these dependencies and
  `hyprpolkitagent`. If polkit reports a missing agent in a plain Hyprland
  session, GFA Tool starts the agent's user service and retries once.
  The **.exe icons** module installs `icoutils`
  if it is missing; its cache cleanup uses the system's `python3`.
- **Open .exe with Proton** installs `umu-launcher` if missing and uses
  `xdg-mime`, `notify-send` and the systemd user session. On Arch it needs the
  `multilib` repository enabled and never edits `pacman.conf`. On Fedora `dnf`
  installs it and there is no `multilib` to enable.
- On Omarchy, the **Windows** modules use the VM installed from the Omarchy
  menu. On plain Arch, install it from **Windows › Windows VM**.
- Actions that change files owned by root ask for your password through
  `pkexec`. The first action that needs a password installs the root-owned
  helpers in `/usr/local/lib/omarchy-tool`. The Arch package bootstraps them
  from its protected package tree. Plugin installs send the current plugin
  contents to the installer on first use and when the manifest version changes.
  If the contents change without a version change, the action stops before
  prompting. Use `gfa-tool system-helpers reinstall` to explicitly approve
  the new contents.

## Install, update and remove

### Omarchy

```bash
omarchy plugin add https://github.com/gsus67/gfa-tool.git --enable
omarchy plugin update io.github.gsus67.omarchy-tool
omarchy plugin remove io.github.gsus67.omarchy-tool
```

The plugin keeps itself up to date: it checks GitHub at startup and every 6
hours, and when there is a new version it runs `omarchy plugin update
io.github.gsus67.omarchy-tool` and shows a notification. `gfa-tool self-update` does the same
on demand.

Your settings are stored in `~/.config/gfa-tool/config.json`, outside the
plugin, so updates never erase them.

The plugin adds a **GFA Tool** application entry that opens its standalone
window.

### Plain Arch Linux (Hyprland)

This checkout builds version **0.0.55**. Clone the repository to build and
install the version on its default branch.

```bash
git clone https://github.com/gsus67/gfa-tool.git
cd omarchy-tool/packaging
bash build.sh -si
```

Run `bash build.sh -si` from `packaging/` in any checkout containing
`packaging/PKGBUILD` and its source files. The script snapshots the package
files from that checkout into `omarchy-tool-source.tar` and passes `-si` to
`makepkg`. It removes the temporary archive when the build finishes, including
on failure. CI uses the same build script.

The package puts the tool in `/usr/share/omarchy-tool`, adds the `gfa-tool` and
`gfa-tool-app` commands (and their old names) to your `PATH`, and installs a
**GFA Tool** application entry. Open it from
the app launcher. Launching it starts the user service in a running UWSM
session, even if you installed the package after signing in. The service
applies saved settings and watches for Windows USB events with the window
closed. It also starts automatically in Hyprland sessions that activate
`graphical-session.target` and export `HYPRLAND_INSTANCE_SIGNATURE` to the
user service manager, as UWSM does. To start it manually, run
`systemctl --user start gfa-tool-session.service`.
If you start Hyprland directly without that target, add
`exec-once = gfa-tool session` to `hyprland.conf` (or its Lua equivalent).

The package includes Chromium for the Windows console and browser peripherals,
Nautilus and its Python bindings for disk views and .exe thumbnails,
`pacman-contrib` for package cache cleanup, and `gnome-keyring` and `libsecret`
for Windows Remote Desktop credentials. **Network per adapter** requires
a running NetworkManager service. **Open .exe with Proton** needs the
`multilib` repository to install `umu-launcher` from the app. Update by
building the new version the same way. [Changelog](CHANGELOG.md)

Removing it takes two steps, because pacman cannot clean your home folder:

```bash
systemctl --user stop gfa-tool-session.service
gfa-tool uninstall            # run as each user who used the package
sudo pacman -R omarchy-tool
```

If you started the worker from Hyprland directly, remove its startup line
from your configuration. Removing either installation keeps shared settings if
the Omarchy plugin or package still uses them. If the last package has already
been removed, run the saved uninstaller from the relevant user's session:

```bash
bash "${XDG_DATA_HOME:-$HOME/.local/share}/gfa-tool/uninstall.sh"
```

The uninstaller uses one password prompt for system changes. If you remove
an older installation before the protected helpers are installed, its system
changes and Windows shares may remain. Reinstall GFA Tool, run
`gfa-tool system-helpers reinstall`, then run the uninstaller again.

### Fedora (preview)

There is no GFA Tool RPM package yet. Install from a checkout after you
install Quickshell. [Fedora package for Quickshell](https://packages.fedoraproject.org/pkgs/quickshell/quickshell/)

```
sudo dnf install -y git jq socat acl polkit
git clone https://github.com/gsus67/gfa-tool ~/gfa-tool
cd ~/gfa-tool
bin/gfa-tool integrations   # adds the app launcher entry
bin/gfa-tool-app            # opens the window
```

Fedora KDE Plasma on Wayland has basic support. The application launcher
opens a standard Quickshell window with a requested size of 560 × 720.
Hyprland rules and shortcuts are skipped in Plasma. `gfa-tool status`
reports `kde` under `platform.compositor`.

GFA Tool reads `/etc/os-release` once and shows the distribution beside its
title. On Fedora and its derivatives it installs packages with `dnf` and checks and removes them
with `rpm` (`bin/distro/fedora.sh`; Docker is `moby-engine`). On a distribution
it does not know, the modules that install packages are hidden and the panel
says so.

**.exe icons** and **Open .exe with Proton** install and uninstall on Fedora as
on Arch: `dnf install -y` adds `icoutils` or `umu-launcher` only if missing, and
`rpm -e` removes it only if the module installed it and no other package needs
it. If your enabled repositories do not have the package, the error names it;
GFA Tool never adds repositories.

## Open the app

Open **GFA Tool** from the application launcher, or run `gfa-tool-app`.
It runs one window at a time: opening it again brings up the same window, and
`gfa-tool-app toggle` closes it if it is open. On Omarchy the window floats at
560x720. For a keyboard shortcut on
plain Hyprland, add to `hyprland.conf`:

```ini
bind = SUPER ALT, T, exec, gfa-tool-app toggle
```

With a Lua Hyprland config, bind the same command with the equivalent syntax
from the [Hyprland wiki](https://wiki.hypr.land/). The tool never edits your
Hyprland configuration outside Omarchy. Update older shortcuts and scripts from
`omarchy-shell omarchy-tool toggle` or `omarchy-tool-app toggle` to
`gfa-tool-app toggle`.

## Leaves no trace

- **Turning a feature off** removes everything that feature wrote to the
  system. Only your choice is remembered (for example, which disks you ticked).
  Proton always keeps your Wine prefix, including installed programs and saves,
  and every copy made with **Proton saves**.
- **Removing the plugin** drops its Omarchy shell entry and lets a remaining
  package take over the launcher and USB shortcut. If it was the last
  installation, cleanup also removes its settings and disks from the Windows
  configuration (asks for your password). The plugin service launches the
  saved copy of `bin/uninstall.sh` when it unloads.
- `gfa-tool uninstall` runs the same cleanup by hand (see
  [Command line](#command-line)).

Files the plugin may write outside its folder, removed by the cleanup except
for the Wine prefix, your Proton copies, diagnostic logs and umu-managed
runtimes/caches:

- `~/.config/gfa-tool/` (settings) and `~/.local/share/gfa-tool/`
  (state and the uninstaller copy), plus the `omarchy-tool` links to them
- `~/.local/share/applications/gfa-tool.desktop`, plus the per-adapter IP
  and DNS entries in `~/.config/omarchy/extensions/omarchy-menu.jsonc` while
  **Network per adapter** is on
- `~/.config/hypr/gfa-tool.lua` and one guarded line in `hyprland.lua`
  (on Omarchy, the floating window rule and the **SUPER + ALT + U** shortcut)
- The `/shared2`, `/shared3` and `/dev/bus/usb` lines in
  `/var/lib/omarchy/windows/docker-compose.yml`
- `/etc/udev/rules.d/70-omarchy-tool-webhid.rules`
- `/var/lib/omarchy-tool/ssh-port` and the one firewall rule **SSH port**
  added (tagged `gfa-tool-ssh` in ufw and nftables), while it is open
- `/usr/local/bin/omarchy-tool-exe-thumbnailer` and
  `~/.local/share/thumbnailers/omarchy-tool-exe.thumbnailer`
- `~/.local/share/applications/omarchy-tool-run-exe.desktop` and Windows MIME
  defaults in user `mimeapps.list` files (previous defaults are restored)
- A GE-Proton version in umu's compatibility directories, removed only if this
  module downloaded it; pre-existing versions are kept
- `~/.local/share/umu/default/` (Wine prefix, **always kept**) and
  `~/.cache/run-exe.log`, `~/.cache/omarchy-tool-proton-prepare.log` (logs, kept)
- The helpers in the `Omarchy Tool` folder inside the Windows `Shared` folder
  (if drive letters are still set in Windows, **Quitar discos** stays so you
  can remove them, and deletes itself when run)

## Modules

### Disk tiles

Install this feature to open Files on **This PC**, with disk cards, usage bars and free/total
space. Opening a drive navigates normally in Nautilus; explicit folder launches
keep their destination.

Requires Nautilus 50/51, `nautilus-python`, GTK4 and libadwaita, included as
dependencies of the Arch package. After enabling,
close Files windows and open Files again. No password, package installation or
interruption of file operations. Disable/uninstall removes the extension and
the added bookmark, preserving existing bookmarks and user edits. The view uses
internal Nautilus structures; see [Disk tiles](docs/DISK_TILES.md) for compatibility,
footprint and tests.

### Windows VM on plain Arch

Open **Windows › Windows VM**, choose RAM, CPU cores and disk size, and click
**Install**. It requires an x86-64 host with KVM and `/dev/net/tun`. The panel
shows free space and reserves another 10 GiB for the download. The VM disk is
stored under `/var/lib/omarchy-tool/windows/storage`. The **Install** button installs
missing `docker`, `docker-compose`, `nftables` and `freerdp` with polkit authorization.
Docker actions use `pkexec`. An existing Omarchy Windows setup blocks installation.

Open the local browser console at `http://127.0.0.1:8006/` and complete Windows
Setup there. Choose Windows 11 Pro, Education or Enterprise for Remote Desktop
hosting. Windows Home has no Remote Desktop server. Create your Windows
account and password in the guest. If Setup cannot find the disk
or network, browse the auxiliary setup drive for `$WinPEDriver$\vioscsi` or
`$WinPEDriver$\NetKVM` and load the corresponding driver. Enable **Remote Desktop**
with Network Level Authentication (NLA) in Windows. Connect from the panel
or run `gfa-tool windows-vm rdp USER` in a terminal. The tool saves the RDP
password in the keyring when an active session exits normally, even without a
window-close event. Follow any prompt to create or unlock your keyring. The tool
warns you if it cannot save the password.
With no keyring available, enter the password each time.
Setup and RDP never put the Windows password in Compose, command arguments or
GFA Tool's state files.

Choose **Windows** in your app menu or **Open Windows** in the panel. During
initial setup, Windows opens in the browser console and the VM stays running.
After setup, click **Connect via RDP** in GFA Tool once to save credentials
for this installation. Dockur records the completed boot when the container
shuts down. Until then, the launcher uses the saved credentials when a quick
Remote Desktop negotiation succeeds. Once the boot is recorded, the launcher
starts the VM as needed and waits for Remote Desktop. When you close the connected
Remote Desktop window, the launcher shuts down the VM. If you restart Windows,
sign out, or disconnect from inside Windows, the launcher leaves the VM running.
If Remote Desktop fails to connect, the client crashes, or you cancel, the
launcher skips automatic shutdown and offers the browser console. To keep the VM
running after closing Remote Desktop, run `gfa-tool windows-vm launch --keep-alive`.
Use `gfa-tool windows-vm launch --no-rdp` to start only the VM.
Run `gfa-tool apply` to refresh the menu entry on an existing installation.

The console at `127.0.0.1:8006` uses an nftables rule to allow only the VM
owner's Linux UID and root. The rule also covers direct access to noVNC and raw
VNC on the VM's Docker bridge, for IPv4 and IPv6. A systemd unit loads the
rule at boot. Docker's automatic restart is disabled, and the container
refuses to start Windows if the rule has not been loaded for the current boot.
Opening an older VM through GFA Tool recreates its container and bridge
with this protection while preserving the disk and shares. The rule reserves
local TCP port 8006 while the VM is installed. RDP on TCP and UDP port 3389
remains reachable by other local accounts and requires Windows credentials.
An older installation needs `nftables` installed before this migration.
The protection trusts programs running as the owner and administrators with
root or Docker access. Administrators must preserve the VM's nftables table
when reloading their firewall. The VM's uninstall removes its table and boot unit.

The VM's Shared folder is a private directory for your account. The setup
creates a `~/Windows` symlink when the path is free. It keeps an existing file
or directory at that path. In the guest, open `\\host.lan\Data` in File Explorer.
Dockur serves this share using guest SMB on the VM's private network. Windows
may block guest shares by default. Enable guest access only inside this VM if
you need the share. [Microsoft's guest SMB settings and risks](https://learn.microsoft.com/en-us/windows-server/storage/file-server/enable-insecure-guest-logons-smb2-and-smb3)

**Disks in Windows** and **Devices in Windows** appear after installation. Use
the panel to return USB devices to Linux.

**Uninstall** in the VM page stops the VM and lets you keep or confirm deletion
of its disk. The shared files are kept either way. In a terminal use
`gfa-tool windows-vm remove --keep-data` or explicitly choose
`--delete-data`. Uninstalling GFA Tool also removes the VM registration
and keeps the disk by default outside a terminal. Use
`gfa-tool uninstall --delete-vm-data` to explicitly delete it.
Packages are kept by default. After removing the VM, run
`gfa-tool windows-vm packages-remove --owned` to remove only the VM packages
that GFA Tool installed.

### Disks in Windows

Shares disks with the Windows VM the same way Omarchy shares `~/Windows`:
as network folders on `\\host.lan` (`Data2` and `Data3`, next to Omarchy's
`Data`). Select a disk mounted directly under `/mnt`, `/media` or
`/run/media/<user>`, or enter your whole home directory under `/home`.
Windows can modify the contents of a shared home. Share paths must be real
directories with root-owned parents that group members and other users cannot
write to. Spaces and printable UTF-8 are allowed. Quotes, backslashes, colons,
commas, hashes, dollar signs and control characters are rejected.

When GFA Tool manages the VM on plain Arch, each extra shared folder must
contain at least one file or directory before starting Windows. If a disk is
empty, add a file on Linux or unshare it in **Disks in Windows**.

If your VM still has unsafe shares from an older version, GFA Tool
announces their removal at login and asks for your password. The saved entries
remain visible in the panel so you can remove them or choose a supported path.
If a shared disk is absent or unmounted, Tool keeps your selection. It removes
the bind only when it applies the configuration (at login or through a Tool
action), or before starting the VM from the Tool console. This may require
your password. If you disconnect the disk after the last apply and start
Windows with Omarchy's launcher, or if you cancel the password prompt to
remove the bind, Docker may still share the local mount-point directory.
After remounting the disk, apply the configuration again to restore a removed
bind. Remounting alone does not apply the configuration.

**Up to 2 disks at a time**, because the Windows image only serves two extra
folders (`Data2` and `Data3`). To use another one, untick one first.

**Drive letters:** Omarchy gives its Shared folder `Z:` once, when Windows is
installed. For your disks you pick the letter in the panel (`X:` and `Y:` by
default) and the plugin puts an **Activar discos** file in Shared › **Omarchy
Tool › Discos**. It does what Omarchy did (`net use X: \\host.lan\Data2
/persistent:yes` and a desktop shortcut) and also names each drive after the
disk in *This PC* (for example "Data (X:)"). Run it once inside Windows; if you
change letters or disks, run it again. **Quitar discos** undoes it and, if the
plugin is off or removed, deletes itself.

How it works: the `dockurr/windows` image used by Omarchy serves `/shared2` and
`/shared3` when they exist. The plugin adds those two lines to the VM
configuration (`/var/lib/omarchy/windows/docker-compose.yml`, owned by root)
with `bin/compose-edit.sh` through `pkexec`, so every change asks for your
password and takes effect the next time Windows starts. That script only
touches those lines and validates the paths. If you reinstall Windows from
Omarchy, the plugin adds them again.

Because they are network folders, a few very strict installers may refuse to
install onto them.

### Devices in Windows

Passes USB devices to the Windows VM so you can use apps that only exist
on Windows (for example **Glorious CORE** for a Glorious Model O 2 mouse).
Windows sees them as if they were plugged into it; **while a device is in
Windows, Linux does not have it** (a USB device can only be in one system at a
time). Up to 4 devices.

- **Install** prepares Windows: the VM gets access to USB
  (`/dev/bus/usb` under `devices`, as documented by `dockurr/windows`), written
  by the same `bin/compose-edit.sh` as the disks, through `pkexec`. It takes
  effect the next time you open Windows.
- **Each device switch** means "in Windows": with Windows open it moves right
  away, otherwise as soon as you open it (the session service watches for it).
  Off, it comes back to Linux right away. It uses the VM's
  QEMU monitor (`bin/usb-live.sh`, with `pkexec`).
- **Without a mouse:** **SUPER + ALT + U** returns everything to Linux and
  turns those switches off, even while the Windows window has the keyboard (a
  `dont_inhibit` binding in `~/.config/hypr/gfa-tool.lua`, loaded by
  `hyprland.lua` with a guarded line). Inside Windows, **Shared › Omarchy Tool ›
  Periféricos › Devolver periféricos a Linux** does the same. When you pass
  something to Windows, a notification reminds you of both ways.

About the cursor: Omarchy shows Windows as a **remote session**; a mouse passed
over USB moves the cursor of the VM's "physical" screen, not the one in that
session. To see it, close the Windows window and use **Open Windows with my
mouse**: it starts Windows without the remote window (`omarchy-windows-vm launch
--keep-alive` with an empty `xfreerdp3` first in `PATH`) and opens its own
screen (the `dockurr/windows` noVNC at `127.0.0.1:8006`) as a web app; sign in
with your Windows password and the passed mouse cursor shows up. When you are
done: **SUPER + ALT + U** and **Shut down Windows**.

### Devices in the browser

Lets the browser talk to the USB devices you tick (WebHID), for web
configurators such as **CORSAIR Web Hub**. Without it, Chromium sees the device
but nothing happens when you click connect, because on Linux only root can use
those devices.

The plugin writes a rule to `/etc/udev/rules.d/70-omarchy-tool-webhid.rules`
(with `bin/udev-webhid.sh` through `pkexec`, so it asks for your password) that
grants access only to your logged-in session. When you untick a device, turn
the feature off or remove the plugin, the rule is deleted and the access already
granted is revoked immediately.

Note: with access, any program in your session can talk to that device (for a
keyboard, that includes reading what you type). Add the devices you want to
configure and remove access when you finish.

### Tabs

The panel opens on **System**. **Windows VM**
contains the available Windows modules and is hidden when none are available.
Click a tab or use **←** and **→** while the list is visible. **Tab** and
**Shift+Tab** follow the normal focus order. Click a module name to open
its page. The back arrow, **Esc**, and the mouse Back button return to its
tab. The mouse Back button has no effect in the list.

Use **Install** or **Uninstall** on features that add system components.

### .exe icons

In the **System** tab, makes Files (Nautilus) show each Windows program's own icon.
Enabling installs `icoutils` if missing and copies the versioned
`bin/exe-thumbnailer` to `/usr/local/bin/omarchy-tool-exe-thumbnailer`, owned
by root with mode 0755. Nautilus runs thumbnailers inside a bubblewrap sandbox
that only sees system directories, so a script under your home cannot run.
The user registration at `~/.local/share/thumbnailers/omarchy-tool-exe.thumbnailer`
handles EXE, MSI and DLL executable MIME types. Only failed GNOME thumbnail
cache entries whose `Thumb::URI` ends in `.exe`, `.msi` or `.dll` (ignoring
case) are cleared so Files retries; other thumbnails stay in place.

`bin/exe-icons.sh` performs installation in one `pkexec` prompt, and removal in
one prompt. Reapplying an identical root-owned system copy asks for no password;
the user registration can be repaired without a prompt. The original manual
`/usr/local/bin/exe-thumbnailer` and `~/.local/share/thumbnailers/exe.thumbnailer`
are adopted only when both match the original files exactly: both are removed
in the same privileged run before registering the replacement.
Turning the module off or uninstalling removes its files and state, and removes
`icoutils` only if this module installed it. Tool keeps packages that were
already installed or that another package depends on. The same rule applies to
`umu-launcher` when removing the Proton module or uninstalling Tool.

### Open .exe with Proton

In the **System** tab, double-click Windows programs (`.exe`/`.msi`) to run
with GE-Proton through `umu-run`. Enabling installs `umu-launcher` in one
`pkexec` prompt only when missing, with
`pacman -S --needed --noconfirm umu-launcher` on Arch or
`dnf install -y umu-launcher` on Fedora. On Arch, if `multilib` is disabled, it
reports an error without changing `pacman.conf`. A pre-existing package is never
removed.

The versioned `bin/run-exe.sh` is installed as a user-owned executable at
`~/.local/share/gfa-tool/exe-proton/run-exe`. After an update, reapply the
enabled module with `gfa-tool exe-proton apply` to refresh the runner.
A hidden `omarchy-tool-run-exe.desktop` handler becomes the default for the five Windows
executable/installer MIME types. The module saves the previous default for each
one once, restores them on disable/uninstall, and unsets ones previously empty.
An exact original `~/.local/bin/run-exe` (SHA-256 match) paired with
`~/.local/share/applications/run-exe.desktop` whose Exec points to it is adopted:
both manual files are removed, leaving one handler. A deleted manual handler
is not restored on disable; modified manual setups are kept.

Preparation runs in a detached systemd user unit, so the panel never waits for
the download or prefix initialization. It notifies “Preparing GE-Proton…” and
then “Ready: you can now double-click .exe files”, or reports a failure.
It uses umu's own `PROTONPATH=GE-Proton umu-run wineboot -u`, and skips this when
GE-Proton already exists in `~/.local/share/umu/compatibilitytools` or
`~/.local/share/Steam/compatibilitytools.d`. Only versions downloaded by this
module are recorded for removal; stopping the module stops background preparation
first. umu's runtime/cache files remain managed by umu.

The runner uses `msiexec /i` for MSI and sends start and failure notifications.
Each launch gets a private log (directory `700`, file `600`) in
`~/.cache/run-exe/`. The filename includes the timestamp, a sanitized program
name of up to 64 characters, the PID and a unique suffix. The log records the
date, program path, command, output, exit code and elapsed seconds.
`~/.cache/run-exe.log` links to the latest launch, and the failure notification
shows the path of its log. Rotation keeps the latest 30 launch logs and
preserves logs in use until their programs exit. Programs still launch if the
cache is unavailable. Preparation logs to
`~/.cache/omarchy-tool-proton-prepare.log`. Its default prefix is
`~/.local/share/umu/default` (`GAMEID=umu-default`), matching the manual setup.
The runner respects `WINEPREFIX`, `GAMEID` and `PROTONPATH` overrides.
**Disabling or uninstalling never deletes this prefix or its games/saves.**
If you want to erase them, delete `~/.local/share/umu/default` yourself.
XDG data/cache locations and umu's `UMU_FOLDERS_PATH` are respected.

### Proton saves

An entry of its own in the **System** tab. Its switch is the automatic copy;
clicking its name opens the page. It copies what
Windows programs keep in the Proton prefix to one archive and restores it later.
It works with **Open .exe with Proton** off, as long as the prefix exists.

- **What is copied:** `Documents`, `Saved Games` and `AppData/{Local,LocalLow,Roaming}`
  under `drive_c/users/steamuser`, leaving out `AppData/Local/{dxvk,Temp,Microsoft,Programs,openvr}`
  and `AppData/Roaming/Microsoft`. Links are never followed. Games opened from
  Steam use their own prefix and are not included.
- **See it first:** the page lists what **Save** will include. **View** lists what
  a copy contains, and only then offers **Load**.
- **Loading** overwrites what the copy holds and leaves everything else, so a slot
  created after the copy stays. It first makes an `antes-de-cargar-…` copy, and
  won't load if that fails. A copy with unsafe paths, links or damage is refused
  whole before anything changes.
- **With Proton open** (a `wineserver` running), saving and loading are refused.
- **Where:** `<folder>/Partidas Proton/`, with `~/Documents` as the default folder.
  A chosen folder must exist and be outside the prefix. If its `Partidas Proton`
  subfolder later goes missing, or its disk is listed in `/etc/fstab` and isn't
  mounted, the copy fails instead of writing to the system disk. A folder that
  uninstalling would delete is refused. Copies are private (`0700`/`0600`);
  disks without Unix permissions, like NTFS, can't enforce that, and a disk shared
  with the Windows VM exposes them there. `AppData` can hold programs' sessions.
- **Automatic copy at startup:** the entry's switch in the System tab, off until you turn
  it on. It needs a chosen folder: without one, turning it on shows a notice in red
  and it stays off. Go into the entry, press **Apply**, then turn it on. It runs once when the
  Omarchy shell starts, from the plugin's existing startup step: no service, timer
  or background process. It makes `automatica-…` only if something changed, skips
  while Proton is open and notifies if the disk is missing. The 5 newest automatic
  copies are kept; manual and `antes-de-cargar` copies are never deleted.
  **The last session has no copy until the next startup, so use Save before
  reinstalling.**

Disabling or uninstalling never touches a copy.

### Cleanup

An entry of its own in the **System** tab, with no switch: nothing stays on
and nothing runs in the background. Sizes are worked out when you open the page,
as real disk use. A row with nothing to clean, or whose tool is missing, isn't
shown. Every **Clean** first says what will go and how much, and asks to confirm.
A notification reports what was freed and what was skipped.

| Row | What goes | What protects you |
|---|---|---|
| Temp files (in RAM) | Your own entries in `/tmp` | Only with nothing open inside and no change in 24 hours; lock files stay |
| Program caches | The `~/.cache` folders you marked | A folder in use, or with a socket or pipe inside, is skipped and named |
| Pacman packages | `paccache -rk3` | Keeps 3 versions of each package; asks for your password |
| Orphan packages | `pacman -Rns` of the current orphans | Lists everything that goes first, dependencies included; asks for your password |
| Crash dumps | Files in `/var/lib/systemd/coredump` | Warns that the diagnosis is lost; asks for your password |
| Journal | `journalctl --rotate --vacuum-size=50M` | Removes whole files, oldest first, until under 50 MB, which can leave much less history; asks for your password |

**Choose** opens the caches with one switch per program of 100 MB or more, and
**Others** for the smaller ones, each with what deleting it costs. Marks are
remembered in your settings, and a new folder starts unmarked. The outer **Clean**
removes what is marked, and isn't available with nothing marked. Loose files in
`~/.cache`, like the Proton logs, stay.

"In use" means open, running or as the working directory of one of your processes,
or holding a mounted disk, and a process of yours that can't be read counts as using
everything, except your session's `systemd` and `(sd-pam)`. Other users' processes
and those the kernel protects (a root-owned `/proc/<pid>`) can't be checked at all:
temp files have the 24 hours as a margin for that, the cache has none. Links are
never followed, and another disk is never entered. Nothing of the plugin runs as root: the password only authorizes
those system commands with fixed arguments, and package names come from `pacman`
at that moment, never from the page. Cleaning can't stop files coming back: if a
program keeps leaving files in `/tmp`, that is for that program to fix.

### Network per adapter

In the **System** tab, lets you pick the adapter (Ethernet or Wi-Fi) when
changing its IP or DNS from the Omarchy menu:

- **Setup › Network › IP** › *adapter*: **DHCP** gets the address and gateway
  from the router again; **Custom** opens a floating terminal that asks for the
  address with its prefix (`192.168.1.20/24`) and the gateway, Enter keeping
  the current value shown in brackets.
- **Setup › Network › DNS** › *adapter*: **DHCP**, **Cloudflare**, **Google** or
  **Custom** (servers separated by spaces, IPv4 or IPv6) for that adapter only.
  Omarchy's own four choices stay above them and still apply to every adapter.

There is one entry per wired or Wi-Fi adapter, shown only while it is
connected: settings belong to the connection active on it (for Wi-Fi, the
network you are on). A ✓ marks the current choice. Input is checked first
(valid IPv4, prefix 1–32, gateway in the same subnet, no network or broadcast
address, valid DNS servers); on any error nothing changes.

Changes go through `nmcli` as the session user: NetworkManager already lets a
local session change connections, so there is no password prompt and nothing
to install. Errors from the menu show as a notification.

Omarchy's DNS choice for every adapter (Cloudflare, Google or Custom) is a
NetworkManager global setting that overrides each adapter's own, so DNS per
adapter is refused with a message until Omarchy's DNS is back on **DHCP**.

A static address gets no DNS from the router. If the adapter has no DNS of its
own, **Custom** IP keeps the servers in use at that moment, and **DHCP** removes
exactly those later, unless they were changed in between. With a static IP,
**DHCP** DNS is refused, since the router would give none.

The module page lists each adapter with its IP and DNS and, with a static IP,
a **Back to DHCP** button. Turning the module off or uninstalling removes the
menu entries and the helper copy in `~/.local/share/gfa-tool/`; the
network keeps whatever was last chosen.

### SSH port

In the **System** tab, lets other computers reach this one over SSH. **Open**
asks you to confirm first (any device that can reach this computer may try to
connect, from the Internet too if your router forwards the port), then for
your password. It starts and enables the SSH server and lets one TCP port
(22 unless you type another) through the firewall that is running: firewalld
on Fedora, ufw or nftables on Arch. It adds one rule for that port only, and
none if the port was already let in; it never turns the firewall off. The port
must be one `sshd` listens on (`Port` in `/etc/ssh/sshd_config`).

**Close** takes back only what **Open** changed, as recorded in
`/var/lib/omarchy-tool/ssh-port`: the rule it added, and sshd only if Open
started or enabled it. SSH opened outside GFA Tool stays open.

The page shows the real state: sshd running, something listening on the port
and the firewall letting it in. firewalld answers any user; ufw and nftables
only answer root, so for them the page trusts the record, and it notices when
nftables reloads its rules (a restart or a reboot) and drops the rule. Install
`openssh` (Arch) or `openssh-server` (Fedora) first.

### Plugins

Turns your installed Omarchy plugins on and off from the panel, with one switch
each. The list comes from `omarchy plugin list`, so plugins you add later show
up by themselves; built-in plugins and GFA Tool itself are left out. It
uses Omarchy's own `omarchy plugin enable|disable`: no password, and nothing is
written outside the plugin's settings. When a bar icon is turned off its place
(section and position) is remembered, and it goes back there when turned on.
It changes nothing by itself, so it has no switch of its own in the panel list.
A full bar plugin is listed without a switch: Omarchy can't turn a bar off,
only swap it with `omarchy bar use`.

## Command line

The panel only calls `bin/gfa-tool`, which you can also use by hand. The
Arch package puts it on your `PATH`. As an Omarchy plugin (or a checkout) it
is not there; add an alias first:

```bash
alias gfa-tool=~/.config/omarchy/plugins/io.github.gsus67.omarchy-tool/bin/gfa-tool
gfa-tool status                          # state of every module (JSON)
gfa-tool uninstall                       # clean up integrations and any unshared settings
gfa-tool self-update                     # update now if there is a new version
gfa-tool windows-disks enable|disable
gfa-tool windows-disks add /mnt/data [Name]
gfa-tool windows-disks remove /mnt/data
gfa-tool windows-disks letter /mnt/data X    # or "next"
gfa-tool web-devices enable|disable
gfa-tool web-devices add 1b1c:2b0d            # vendor:product (lsusb)
gfa-tool web-devices remove 1b1c:2b0d
gfa-tool exe-icons enable|disable
gfa-tool exe-proton enable|disable
gfa-tool exe-proton saves-list                # JSON: what a copy would hold, and the copies
gfa-tool exe-proton saves-preview NAME        # JSON: what a copy contains
gfa-tool exe-proton saves-save
gfa-tool exe-proton saves-load NAME
gfa-tool exe-proton saves-folder /mnt/datos   # "" goes back to the default, and turns the automatic copy off
gfa-tool proton-saves enable|disable          # the automatic copy; needs a chosen folder
gfa-tool cleanup list                         # JSON: what can be cleaned
gfa-tool cleanup cache-mark '["uv"]' on|off
gfa-tool cleanup clean tmp|paccache|coredumps|journal
gfa-tool cleanup clean cache '["uv"]'         # only folders already marked
gfa-tool cleanup clean orphans REVISION       # the revision from cleanup list
gfa-tool network-ip enable|disable
gfa-tool network-ip dhcp enp6s0              # adapter back to DHCP
gfa-tool ssh-port open [2222]                # start sshd and open the port (22 by default)
gfa-tool ssh-port close                      # undo only what open did
gfa-tool usb-windows enable|disable
gfa-tool usb-windows add 093a:822a            # vendor:product (lsusb)
gfa-tool usb-windows remove 093a:822a
gfa-tool usb-windows move linux|windows 093a:822a  # with Windows open
gfa-tool usb-windows move linux --all            # same as SUPER+ALT+U
gfa-tool plugins on|off io.github.gsus67.omarchy-taskbar
```

## Adding a module

1. `bin/modules/<name>.sh` with `<name>_<action>` functions. It must have
   `<name>_enable`, `<name>_disable`, `<name>_status` (JSON with `enabled`) and
   `<name>_apply`. When disabled, `apply` must delete everything the module
   wrote. The Proton module keeps its partial setup if installation was left
   incomplete, until the user retries **Install** or explicitly disables the
   module. If a module touches anything outside its folder, add its cleanup
   to `bin/uninstall.sh`.
2. `modules/<Name>.qml`: the module page. It receives `status` and calls
   `tool.run([...])`.
3. Add it to the `modules` list in `ToolPanel.qml`. Set `tab: "omarchy"` or
   `tab: "windows"` and place it in display order within that tab. The panel
   shows the module's name and its control, if it has one.

## Tests

```bash
bash tests/run.sh
bash tests/i18n.sh
omarchy plugin validate .
```

## License

[MIT](LICENSE)
