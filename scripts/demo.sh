#!/bin/zsh
# Opens Summit with sample data in a separate database (your real data is untouched).
set -euo pipefail
cd "$(dirname "$0")/.."
[ -d build/Summit.app ] || ./scripts/build-app.sh
mkdir -p "$HOME/Library/Application Support/Summit"
open -n --env SUMMIT_DB_PATH="$HOME/Library/Application Support/Summit/demo.sqlite" build/Summit.app --args --demo
