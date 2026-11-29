# shellcheck shell=bash
# Sourced by tests/run.sh. The repository is also the Omarchy plugin folder
# (`omarchy plugin add` clones it), so it must pass Omarchy's own checks.
# Check expressions expand through eval, so their variables look unused.
# shellcheck disable=SC2016,SC2034,SC2154

# Run on its own (bash tests/plugin.sh), it runs the suite it belongs to.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then exec bash "$(dirname -- "$0")/run.sh"; fi

# Omarchy's validator refuses any symlink inside a plugin folder, and
# `omarchy plugin add|update` stop on it.
check "plugin: no symlink anywhere in the plugin folder" \
  'plugin_links=$(find "$repo" \( -path "$repo/.git" -o -name ".omarchy-tool-test.*" \) -prune -o -type l -print) && [[ -z $plugin_links ]]'
check "plugin: Commons and Ui are real folders at the top" \
  '[[ -d $repo/Commons && ! -L $repo/Commons && -f $repo/Commons/qmldir && -d $repo/Ui && ! -L $repo/Ui && -f $repo/Ui/qmldir ]]'
check "plugin: no second copy of Commons or Ui under app/" '[[ ! -e $repo/app/Commons && ! -e $repo/app/Ui ]]'
check "plugin: manifest entry points exist" \
  'jq -e ".schemaVersion == 1 and (.id | test(\"^[a-z0-9.-]+$\")) and (.version | test(\"^[0-9]+\\\\.[0-9]+\\\\.[0-9]+$\"))" "$repo/manifest.json" >/dev/null && [[ -f $repo/$(jq -r .entryPoints.service "$repo/manifest.json") ]]'

# Local run logs and scratch folders never reach a commit made with git add -A.
check "plugin: local run logs and scratch folders are ignored by git" \
  '(cd -- "$repo" && git check-ignore -q --no-index .superpowers-run.log && git check-ignore -q --no-index .tmp && git check-ignore -q --no-index .tmp/x)'

plugin_validator=${OMARCHY_TOOL_PLUGIN_VALIDATE:-/usr/share/omarchy/bin/omarchy-plugin-validate}
if [[ -x $plugin_validator ]]; then
  # What `omarchy plugin add` gets: the files git tracks or would track.
  plugin_copy="$work/plugin copy/io.github.gsus67.omarchy-tool"
  mkdir -p -- "$plugin_copy"
  (cd -- "$repo" && git ls-files -z --cached --others --exclude-standard | xargs -0 cp --parents -a -t "$plugin_copy" -- 2>/dev/null)
  check "plugin: Omarchy's validator accepts the plugin folder" \
    '"$plugin_validator" "$plugin_copy" >"$work/plugin-validate.log" 2>&1'
else
  echo "skip - omarchy-plugin-validate is not installed"
fi
