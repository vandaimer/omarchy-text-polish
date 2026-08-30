#!/bin/bash

set -euo pipefail

readonly ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
readonly HELPER="$ROOT_DIR/text-polish"
fixture=$(mktemp -d /tmp/omarchy-text-polish-menu-test.XXXXXX)
trap 'rm -rf -- "$fixture"' EXIT

mkdir -p "$fixture/bin" "$fixture/config/omarchy/extensions" "$fixture/state"

cat >"$fixture/bin/omarchy" <<'SCRIPT'
#!/bin/bash
[[ ${1:-} == menu && ${2:-} == refresh ]]
printf 'refresh\n' >>"${MOCK_REFRESH_FILE:?}"
SCRIPT
chmod +x "$fixture/bin/omarchy"

export XDG_CONFIG_HOME="$fixture/config"
export PATH="$fixture/bin:$PATH"
export MOCK_REFRESH_FILE="$fixture/state/refreshes"
menu_file="$XDG_CONFIG_HOME/omarchy/extensions/omarchy-menu.jsonc"

cat >"$menu_file" <<'JSONC'
{
  // Keep this entry and comment intact.
  "personal.notes": {"label": "Notes", "action": "true"},
}
JSONC

"$HELPER" menu add >/dev/null
grep -Fq '"apps.text-polish": {' "$menu_file"
! grep -Eq '^[[:space:]]*"text-polish":[[:space:]]*\{' "$menu_file"
grep -Fq '"personal.notes"' "$menu_file"
grep -Fq '// Keep this entry and comment intact.' "$menu_file"
[[ $(grep -Fc '"apps.text-polish": {' "$menu_file") == 1 ]]
"$HELPER" menu status | grep -Fq 'registered under Apps'

"$HELPER" menu add >/dev/null
[[ $(grep -Fc '"apps.text-polish": {' "$menu_file") == 1 ]]

"$HELPER" menu remove >/dev/null
! grep -Fq 'vandaimer.text-polish' "$menu_file"
grep -Fq '"personal.notes"' "$menu_file"

cat >"$menu_file" <<'JSONC'
{
  // BEGIN vandaimer.text-polish
  "text-polish": {
    "icon": "󰚩",
    "label": "Text Polish",
    "action": "omarchy-shell shell toggle vandaimer.text-polish"
  },
  // END vandaimer.text-polish
}
JSONC

"$HELPER" menu add >/dev/null
grep -Fq '"apps.text-polish": {' "$menu_file"
! grep -Eq '^[[:space:]]*"text-polish":[[:space:]]*\{' "$menu_file"
[[ $(grep -Fc '// BEGIN vandaimer.text-polish' "$menu_file") == 1 ]]
[[ $(grep -Fc '// END vandaimer.text-polish' "$menu_file") == 1 ]]
[[ $(wc -l <"$MOCK_REFRESH_FILE") == 3 ]]

printf 'Menu placement and migration tests passed.\n'
