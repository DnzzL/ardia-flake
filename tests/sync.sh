#!/usr/bin/env bash
# Tests ardia-sync through its seam: a spec file in, `ardia call`s out.
# Usage: tests/sync.sh [path/to/ardia-sync]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
sync=${1:-$here/../sync/ardia-sync.sh}
fails=0

setup() {
  export STUB_DIR; STUB_DIR=$(mktemp -d)
  export ARDIA_CLI=$here/stub/ardia
  export ARDIA_SYNC_STATE=$STUB_DIR/state/prompted
  cat >"$STUB_DIR/profiles.json" <<'EOF'
[{"id":"p1","name":"Personal","color":"red","icon":null,"theme":null,"default":true,
  "sharesDataWith":[],"shareTopApps":false,"syncTabs":false,"pinnedCollapsed":false},
 {"id":"p2","name":"Old","color":"neutral","icon":null,"theme":null,"default":false,
  "sharesDataWith":[],"shareTopApps":false,"syncTabs":false,"pinnedCollapsed":false}]
EOF
  echo "p1/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" >"$STUB_DIR/installed"
  spec=$STUB_DIR/spec.json
  cat >"$spec" <<'EOF'
{"order": ["Work", "Personal"],
 "spaces": {
  "Client": {"color": null, "icon": null, "shareDataWith": "Work", "shareTopApps": null,
             "pinnedCollapsed": null, "syncTabs": null, "default": false, "extensions": []},
  "Personal": {"color": "green", "icon": "🏠", "shareDataWith": null, "shareTopApps": null,
               "pinnedCollapsed": true, "syncTabs": null, "default": false,
               "extensions": ["aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"]},
  "Work": {"color": "blue", "icon": "💼", "shareDataWith": null, "shareTopApps": null,
           "pinnedCollapsed": null, "syncTabs": null, "default": true,
           "extensions": ["aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"]}
 }}
EOF
}

expect() { # expect <description> <grep -x pattern on calls>
  if grep -qxF -- "$2" "$STUB_DIR/calls"; then echo "ok   $1"; else
    echo "FAIL $1: no call '$2'"; echo "--- calls:"; cat "$STUB_DIR/calls"; fails=$((fails + 1)); fi
}
refute() {
  if grep -qF -- "$2" "$STUB_DIR/calls"; then
    echo "FAIL $1: unexpected '$2'"; fails=$((fails + 1)); else echo "ok   $1"; fi
}

setup
touch "$STUB_DIR/down"
out=$("$sync" "$spec" 2>&1) && echo "ok   app down → exit 0" || { echo "FAIL app down → exit $?"; fails=$((fails + 1)); }
grep -q "skip" <<<"$out" && echo "ok   app down → says skip" || { echo "FAIL app down: $out"; fails=$((fails + 1)); }

setup
"$sync" "$spec" 2>"$STUB_DIR/err"
expect "creates missing space" 'profiles.create {"color":"blue","icon":"💼","name":"Work"}'
expect "creates sharing space after its source" 'profiles.create {"name":"Client","shareDataWith":"p-Work"}'
expect "fixes drifted colour" 'profiles.setLook {"color":"green","profile":"p1"}'
expect "fixes drifted icon and switch" 'profiles.update {"icon":"🏠","pinnedCollapsed":true,"profile":"p1"}'
expect "sets default" 'profiles.setDefault {"profile":"p-Work"}'
expect "offers missing extension per space" 'extensions.install {"profile":"p-Work","webStore":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}'
expect "offers it in the other space too" 'extensions.install {"profile":"p1","webStore":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}'
expect "reorders, undeclared last" 'profiles.reorder {"profiles":["p-Work","p1","p2","p-Client"]}'
refute "never deletes" 'profiles.delete'
grep -q '"Old"' "$STUB_DIR/err" && echo "ok   warns on undeclared space" || { echo "FAIL no warning for Old"; fails=$((fails + 1)); }

: >"$STUB_DIR/calls"
"$sync" "$spec" 2>/dev/null
refute "second run creates nothing" 'profiles.create'
refute "second run doesn't re-prompt" 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
refute "second run leaves look alone" 'profiles.setLook'
refute "second run keeps order" 'profiles.reorder'

[[ $fails == 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
