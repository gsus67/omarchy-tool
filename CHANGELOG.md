# Changelog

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
