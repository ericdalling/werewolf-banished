#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../Web"
npm ci
npm run build -- --outDir ../Apps/Shared/ControllerWeb --emptyOutDir

mkdir -p ../Apps/Shared/ControllerWeb/art
cp ../Assets/Branding/Storybook/{village-scenes,roles-and-clues,village-portraits-01-10,village-portraits-11-20}.webp ../Apps/Shared/ControllerWeb/art/
