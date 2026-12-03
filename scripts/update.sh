#!/usr/bin/env bash
# Point sources.json at Ardia's latest stable release (pre-releases skipped).
# Uses the release's own .sha256 files: nothing large is downloaded.
set -euo pipefail
cd "$(dirname "$0")/.."

repo=ardia-browser/ardia
tag=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" | jq -r .tag_name)
version=${tag#v}
[[ "$version" == "$(jq -r .version sources.json)" ]] && { echo "already $version"; exit 0; }

url="https://github.com/$repo/releases/download/$tag/Ardia-$version-linux-x64.tar.xz"
hex=$(curl -fsSL "$url.sha256" | awk '{print $1}')
[[ "$hex" =~ ^[0-9a-f]{64}$ ]] || { echo "bad sha256 for $url: $hex" >&2; exit 1; }
hash=$(nix hash convert --hash-algo sha256 --to sri "$hex")

jq --arg v "$version" --arg u "$url" --arg h "$hash" \
  '.version = $v | .["x86_64-linux"] = {url: $u, hash: $h}' sources.json >sources.json.tmp
mv sources.json.tmp sources.json
echo "updated to $version"
