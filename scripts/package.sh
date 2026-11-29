#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build kindlehome.koplugin-v<version>.zip from the tracked tree.
#
# The archive layout is the one KOReader expects after extraction into
# plugins/: a top-level kindlehome.koplugin/ directory. `git archive` only
# packages committed files (the last commit), so run it after committing.
set -euo pipefail

cd "$(dirname "$0")/.."

version=$(sed -n 's/.*version = "\([^"]*\)".*/\1/p' kindlehome.koplugin/_meta.lua | head -1)
if [ -z "$version" ]; then
    echo "FAIL: no version in kindlehome.koplugin/_meta.lua" >&2
    exit 1
fi

out="kindlehome.koplugin-v${version}.zip"
rm -f "$out"
git archive --format=zip --prefix=kindlehome.koplugin/ -o "$out" HEAD:kindlehome.koplugin
echo "OK: $out"
