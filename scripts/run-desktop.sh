#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
DATA="${XDG_DATA_HOME:-$HOME/.local/share}/CASTR_Budget"
mkdir -p "$DATA"

export BUDGET_BIND=127.0.0.1
export BUDGET_PORT=8787
export BUDGET_DATA_DIR="$DATA"

cd "$ROOT"
cargo build -p server
cd "$ROOT/apps/app"
if flutter devices | grep -q linux; then
  flutter run -d linux
elif flutter devices | grep -q macos; then
  flutter run -d macos
else
  echo "No Linux or macOS Flutter device is available."
  exit 1
fi
