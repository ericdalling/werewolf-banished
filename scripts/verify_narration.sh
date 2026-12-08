#!/usr/bin/env bash
set -euo pipefail

asset_dir=${1:?pass the built .app}/Narration
while read -r cue; do
  if [[ ! -s "$asset_dir/$cue.mp3" ]]; then
    echo "Missing or empty bundled narration cue: $cue" >&2
    exit 1
  fi
done < <(awk '$1 == "case" { print $2 }' Apps/Shared/NarrationClip.swift)
