# Changelog

## 0.0.46

- The Arch package includes the polkit agent, Chromium, Nautilus integration
  and the desktop helpers used by Extras. Opening the packaged app starts
  its user service in the current Hyprland session.
- On plain Arch, when polkit reports that a graphical session lacks an
  authentication agent, the app starts the agent's user service and retries
  authorization once.
- The Windows VM launcher opens the console while the container is downloading
  or starting. The app shows the console URL and browser setup instructions
  if opening it fails.
- The Windows VM launcher removes unavailable or unsafe disk mounts even
  when the container is already running.
- The Windows VM page explains why the RDP button is disabled and identifies
  the Windows editions that can host a Remote Desktop session.
- The Windows VM RDP client starts without an inherited FreeRDP log filter.
  Removing the VM clears its saved RDP certificate when the disk is deleted.
- The back button uses a standard arrow glyph.
- Open .exe with Proton keeps offering Install when setup fails and explains
  how to meet prerequisites such as `multilib`. Startup preserves partial setup
  for retry and skips the authentication prompt for removing it. Setup stops if
  it cannot save the files needed to uninstall. A failed reapply preserves the
  enabled setting for existing installations.
- Disk tiles displays its error prefix and built-in diagnostics in the selected
  language, including errors from the cached cleanup helper.
