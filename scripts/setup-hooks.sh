#!/bin/sh
set -e

REPO_ROOT="$(git rev-parse --show-toplevel)"
HOOK_TARGET="$REPO_ROOT/.git/hooks/pre-commit"

HOOK_SOURCE="../../scripts/pre-commit"

chmod +x "$REPO_ROOT/scripts/pre-commit"

if [ -e "$HOOK_TARGET" ] && [ ! -L "$HOOK_TARGET" ]; then
  echo "Error: $HOOK_TARGET already exists as a physical file."
  echo "Please back it up and delete it, then run this script again."
  exit 1
fi

ln -sf "$HOOK_SOURCE" "$HOOK_TARGET"

echo "Git hooks setup completed: $HOOK_TARGET -> $HOOK_SOURCE"
