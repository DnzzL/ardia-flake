#!/usr/bin/env bash
# ardia-sync SPEC.json: bring Ardia's spaces in line with SPEC through the
# control socket (`ardia call`). Creates and updates, never deletes.
# An extension missing from a space opens its store page once; the user adds
# it. Declined offers aren't repeated (ARDIA_SYNC_STATE; delete it to re-offer).
#
# SPEC: {"order": [name…], "spaces": {name: {color, icon, shareDataWith,
#        shareTopApps, pinnedCollapsed, syncTabs, default, extensions}}}
# null fields are left as they are.
set -uo pipefail

spec=${1:?usage: ardia-sync SPEC.json}
ardia=${ARDIA_CLI:-ardia}
state=${ARDIA_SYNC_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/ardia-nix/prompted}
failed=0

call() { "$ardia" call "$1" --params "$2" --json; }
act() { # act METHOD PARAMS: a change; logs it, counts a failure, carries on
  echo "ardia-sync: $1 $2" >&2
  call "$1" "$2" || { failed=1; return 1; }
}
refresh() { profiles=$(call profiles.list '{}' | jq -c 'if type == "array" then . else .result end'); }
row() { jq -c --arg n "$1" 'first(.[] | select(.name == $n)) // empty' <<<"$profiles"; }

if ! refresh 2>/dev/null; then
  echo "ardia-sync: Ardia not reachable (not running, or command-line control off); skip" >&2
  exit 0
fi

mkdir -p "$(dirname "$state")" && touch "$state"

# Spaces that share another's data are created after it.
while IFS= read -r entry; do
  name=$(jq -r .key <<<"$entry")
  want=$(jq -c .value <<<"$entry")
  have=$(row "$name")

  if [[ -z "$have" ]]; then
    params=$(jq -c --arg n "$name" '{name: $n} + ({color, icon, shareTopApps} | with_entries(select(.value != null)))' <<<"$want")
    src=$(jq -r '.shareDataWith // empty' <<<"$want")
    if [[ -n "$src" ]]; then
      src_id=$(row "$src" | jq -r '.id // empty')
      if [[ -z "$src_id" ]]; then
        echo "ardia-sync: $name shares data with $src, which doesn't exist; skipped" >&2
        failed=1
        continue
      fi
      params=$(jq -c --arg s "$src_id" '. + {shareDataWith: $s}' <<<"$params")
    fi
    act profiles.create "$params" >/dev/null || continue
    refresh
    have=$(row "$name")
  fi
  # shareDataWith only applies at creation: Ardia can't change it afterwards.

  id=$(jq -r .id <<<"$have")

  color=$(jq -r --argjson h "$have" 'select(.color != null and .color != $h.color) | .color' <<<"$want")
  [[ -n "$color" ]] && act profiles.setLook "$(jq -cn --arg p "$id" --arg c "$color" '{profile: $p, color: $c}')" >/dev/null

  patch=$(jq -c --argjson h "$have" '{icon, pinnedCollapsed, shareTopApps, syncTabs}
    | with_entries(select(.value != null and .value != $h[.key]))' <<<"$want")
  [[ "$patch" != "{}" ]] && act profiles.update "$(jq -c --arg p "$id" '. + {profile: $p}' <<<"$patch")" >/dev/null

  if [[ $(jq -r .default <<<"$want") == true && $(jq -r .default <<<"$have") != true ]]; then
    act profiles.setDefault "$(jq -cn --arg p "$id" '{profile: $p}')" >/dev/null
  fi

  while IFS= read -r ext; do
    grep -qxF "$id/$ext" "$state" && continue
    reply=$(call extensions.install "$(jq -cn --arg p "$id" --arg e "$ext" '{profile: $p, webStore: $e}')") || { failed=1; continue; }
    if [[ $(jq -r '.result.waiting // .waiting' <<<"$reply") == true ]]; then
      echo "ardia-sync: offered $ext in $name" >&2
      echo "$id/$ext" >>"$state"
    fi
  done < <(jq -r '.extensions[]' <<<"$want")
done < <(jq -c '.spaces | to_entries | sort_by(.value.shareDataWith != null) | .[]' "$spec")

refresh
order=$(jq -c --argjson p "$profiles" '
  [.order[] as $n | $p[] | select(.name == $n) | .id] as $first
  | $first + [$p[].id | select(IN($first[]) | not)]' "$spec")
if [[ $(jq '.order | length' "$spec") -gt 0 && "$order" != "$(jq -c 'map(.id)' <<<"$profiles")" ]]; then
  act profiles.reorder "$(jq -c '{profiles: .}' <<<"$order")" >/dev/null
fi

jq -r --slurpfile s "$spec" '.[].name | select(IN($s[0].spaces | keys[]) | not)' <<<"$profiles" |
  while IFS= read -r name; do
    echo "ardia-sync: space \"$name\" isn't declared; left alone" >&2
  done

exit $failed
