# Changelog

## 0.0.56

- **Open .exe with Proton** works on Fedora releases whose repositories lack `umu-launcher`: GFA Tool downloads the official 1.4.4 zipapp, checks its SHA-256 and installs it for your user only, without a password. Turning the module off removes it.
- On Fedora, the same module also installs the 32-bit Vulkan, Mesa, TLS, X11, sound and font libraries Windows games need, in the same `dnf` transaction. Turning it off removes only the ones it installed and no other package needs.

## 0.0.55

- Fedora KDE Plasma (Wayland) has basic support. The launcher opens a standard Quickshell window with a requested size of 560 × 720. Hyprland window rules, shortcuts and live integrations are skipped on other desktops.
- `gfa-tool status` reports `platform.compositor` as `hyprland`, `kde` or `other`. The panel shows a short notice outside Hyprland.

## 0.0.54

- **.exe icons** and **Open .exe with Proton** install and uninstall on Fedora: `dnf` adds `icoutils` and `umu-launcher`, with no `multilib` step, and `rpm -e` removes them only if the module installed them. Arch works as before.
- If the enabled Fedora repositories do not have a package, the error names it, in English or Spanish, instead of a generic failure. GFA Tool never adds repositories.
- Both modules claim a package only when their own transaction installed it, so one that another process installs at the same time is never removed. On Fedora, a failed `rpm` query no longer counts as a missing package.
- **.exe icons** notices when `icoutils` is missing and installs it again.
- New tests in `tests/exe-fedora.sh` cover installing, uninstalling and `dnf`/`rpm` failures with fake commands.

## 0.0.53

- Long operations show a compact progress strip (#39): a 4 px bar under the page and one line with the current step, the percent when it is known and the elapsed time. Without a percent the bar sweeps (indeterminate). No popup: it takes no focus or clicks, so the keyboard, Esc and the back button keep working.
- Actions can report progress by printing `gfa-progress: <0-100|-> <step>` on stdout; the panel translates the step and ignores any other output. The model lives in `Ui/progress.js` and is tested in `tests/test_progress.py`.

## 0.0.52

- New **SSH port** page in System (#38). **Open** starts and enables the SSH server and lets one TCP port (22 unless you choose another) through the firewall that is running: firewalld on Fedora, ufw or nftables on Arch. It asks for confirmation first, warning that any device that can reach this computer may try to connect, and then for your password. **Close** takes back only what Open changed: the one rule it added, and sshd only if Open started or enabled it. A rule or a running sshd that was there before stays.
- The page shows the real state: whether sshd is running, something listens on the port and the firewall lets it in. ufw and nftables only answer root, so for them it trusts the record kept in `/var/lib/omarchy-tool/ssh-port`, and it notices when nftables reloads its rules and drops the one Tool added.
- From the command line: `gfa-tool ssh-port open [port]` and `gfa-tool ssh-port close`. Uninstalling GFA Tool closes the port if Tool opened it.

## 0.0.51

- First step towards Fedora (#36). GFA Tool reads the distribution once from `/etc/os-release` and shows its name beside the title, in the panel and in `gfa-tool help`. `gfa-tool status` reports it as `platform.distro` and `platform.distroName`.
- Package commands live in one small file per distribution, `bin/distro/arch.sh` (pacman) and `bin/distro/fedora.sh` (dnf to install, rpm to check and remove), with the same names. The .exe icons, Proton, Windows VM and disk tiles modules use them instead of calling pacman.
- On Fedora, removing a package GFA Tool installed uses `rpm -e`, so a package another one needs stays, as with pacman. Docker is `moby-engine`.
- Fedora means `ID=fedora`, or an `ID_LIKE` with `fedora` and without `rhel` or `centos`, with `dnf` installed. Rocky, Alma and CentOS Stream are not Fedora. Image-based systems (`/run/ostree-booted`: Silverblue, Kinoite, Bazzite) are unsupported and get their own notice.
- On any other distribution the modules that install packages are hidden, and the panel and `gfa-tool help` say why. `gfa-tool status` reports the notice as `platform.distroNotice`.
- The disk tiles check no longer assumes Arch when it does not know the distribution, and a missing package tool is a clear error. Removing the Windows VM packages checks the exact package name, as removing any other package does.
- Still to do: an RPM spec and Fedora CI. Cleanup's pacman cache and orphan rows only appear where pacman exists.

## 0.0.50

- Omarchy Tool is now GFA Tool. The commands are `gfa-tool` and `gfa-tool-app`. `omarchy-tool` and `omarchy-tool-app` still work as aliases until v0.1.0.
- The window is titled "GFA Tool" and its IPC target is `gfa-tool`. The package installs `gfa-tool.desktop` and `gfa-tool-session.service`.
- The first run moves `~/.config/omarchy-tool` and `~/.local/share/omarchy-tool` to `gfa-tool` and leaves a link with the old name. It never deletes anything. If both folders exist, the new one is used.
- On Omarchy, `~/.config/hypr/gfa-tool.lua` makes the window float at 560x720. It replaces the old `omarchy-tool.lua` and its line in `hyprland.lua`, and every other line stays.
- The system paths (`/usr/local/lib/omarchy-tool`, `/var/lib/omarchy-tool/windows`, `/usr/share/omarchy-tool`), the plugin id and the package name do not change.

## 0.0.49

- Two tabs, System and Windows VM, replace the grouped list and Extras.
- The panel uses compact module cards and supports the mouse Back button.
- Tabs look like a switch; the System tab groups its modules under headings.
- Each row shows an icon, a short description and an "Installed" pill; keyboard focus draws an accent border.
- The IPC `list` command now returns every module from every tab, System first and Windows last, with no extras.

## 0.0.48

- Keep Omarchy Tool rows, controls, and messages legible in light and dark themes.
- Honor zero-width borders and keep translucent gradients out of control fills.

## 0.0.47

- Opening an EXE or MSI with Proton creates a private log with command output,
  exit status and elapsed time. The runner keeps up to 30 launch logs and
  points `~/.cache/run-exe.log` to the latest. If the cache is unavailable,
  Proton still launches the program.
- Reapplying an enabled Proton module after updating refreshes its installed
  runner and keeps the saved file associations.

## 0.0.46

- The Arch package includes the polkit agent, Chromium, Nautilus integration
  and the desktop helpers used by Extras. Opening the packaged app starts
  its user service in the current Hyprland session.
- On plain Arch, when polkit reports that a graphical session lacks an
  authentication agent, the app starts the agent's user service and retries
  authorization once.
- On plain Arch, the app menu shows **Windows** with a dedicated icon. The
  launcher opens the browser console during setup. Once Windows has booted from
  its installed disk, the launcher waits for Remote Desktop, connects with the
  saved keyring credentials and shuts down the VM when you close the Remote
  Desktop window. Restarting, signing out, or disconnecting from inside Windows
  leaves the VM running. A connection failure, client crash, or cancellation
  skips automatic shutdown and offers the browser console. The panel saves
  credentials when an active session exits normally, even without a window
  close. `--keep-alive` skips shutdown and `--no-rdp` starts only the VM.
- The Windows VM launcher removes unavailable or unsafe disk mounts even
  when the container is already running.
- The Windows VM page explains why the RDP button is disabled and identifies
  the Windows editions that can host a Remote Desktop session.
- The Windows VM launcher verifies RDP activation and window closure using its
  own FreeRDP log filter. Removing the VM clears its saved RDP certificate when
  the disk is deleted.
- The Arch package includes GNOME Keyring and libsecret. Windows VM status
  recognizes an activatable Secret Service. Credential operations allow time
  to create or unlock the keyring, and the app warns when a save fails.
- The back button uses a standard arrow glyph.
- Open .exe with Proton keeps offering Install when setup fails and explains
  how to meet prerequisites such as `multilib`. Startup preserves partial setup
  for retry and skips the authentication prompt for removing it. Setup stops if
  it cannot save the files needed to uninstall. A failed reapply preserves the
  enabled setting for existing installations.
- Disk tiles displays its error prefix and built-in diagnostics in the selected
  language, including errors from the cached cleanup helper.
