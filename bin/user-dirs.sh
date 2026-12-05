# shellcheck shell=bash
# The tool was called omarchy-tool until v0.0.50. Its folders under
# ~/.config and ~/.local/share move once to gfa-tool, and the old name stays
# as a link to the new folder, so older copies and scripts keep finding them.
# Sourced by bin/gfa-tool and bin/uninstall.sh.
#
# Nothing is ever deleted or overwritten: with both folders present the new
# one wins and the old one is left as it is. An old name that is a link to a
# folder (dotfiles, another disk) stays, and the new name becomes a link to
# the same place; a broken link or anything that is not a folder is left
# alone. Running it again changes nothing.

# user_dir_migrate <parent folder>
user_dir_migrate() {
  local old="$1/omarchy-tool" new="$1/gfa-tool" target
  [[ -d $old ]] || return 0
  [[ ! -e $new && ! -L $new ]] || return 0
  if [[ -L $old ]]; then
    target=$(readlink -- "$old") || return 0
    # A relative target is relative to the folder that holds the link.
    [[ $target == /* ]] || target="$1/$target"
    ln -s -T -- "$target" "$new" 2>/dev/null || :
    return 0
  fi
  # -n: another process may have created the new folder in the meantime.
  mv -n -T -- "$old" "$new" 2>/dev/null || :
  if [[ -d $new && ! -e $old && ! -L $old ]]; then
    ln -s -T -- gfa-tool "$old" 2>/dev/null || :
  fi
  return 0
}

# Both folders, unless the environment chose them.
user_dirs_migrate() {
  [[ -n ${OMARCHY_TOOL_CONFIG_DIR:-} ]] || user_dir_migrate "${XDG_CONFIG_HOME:-$HOME/.config}"
  [[ -n ${OMARCHY_TOOL_STATE_DIR:-} ]] || user_dir_migrate "${XDG_DATA_HOME:-$HOME/.local/share}"
  return 0
}
