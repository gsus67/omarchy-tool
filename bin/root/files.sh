# shellcheck shell=bash
# Fixed, relative paths in the package/plugin tree. Installed files are flat.
# shellcheck disable=SC2034 # This file is sourced by the installer and CLI.
system_sources=(
  bin/root/root.sh
  bin/root/files.sh
  bin/root/install.sh
  bin/system-trust.sh
  bin/system-package.sh
  bin/distro.sh
  bin/distro/arch.sh
  bin/distro/fedora.sh
  bin/compose-edit.sh
  bin/windows-vm.sh
  bin/windows-vm-paths.sh
  bin/share-paths.sh
  bin/udev-webhid.sh
  bin/ssh-port.sh
  bin/usb-live.sh
  bin/exe-icons.sh
  bin/exe-thumbnailer
  bin/exe-proton.sh
  bin/localize.sh
  i18n/messages.json
)
