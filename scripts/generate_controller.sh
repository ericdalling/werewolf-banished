#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../Web"
npm ci
npm run build -- --outDir ../Apps/Shared/ControllerWeb --emptyOutDir
