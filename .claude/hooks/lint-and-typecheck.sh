#!/usr/bin/env bash
# Runs lint and typecheck on the files that were just written.
# CLAUDE_FILE_PATHS is set by Claude Code to the changed file path(s).

set -euo pipefail

FILES="${CLAUDE_FILE_PATHS:-}"

if [ -z "$FILES" ]; then
  echo "No file paths provided — skipping lint." >&2
  exit 0
fi

FAILED=0

for FILE in $FILES; do
  # Skip non-existent files (e.g. deleted files)
  [ -f "$FILE" ] || continue

  # Only process TypeScript files
  if [[ "$FILE" != *.ts && "$FILE" != *.tsx ]]; then
    continue
  fi

  echo "Checking: $FILE"

  # Determine which package this file belongs to
  PACKAGE_DIR=$(echo "$FILE" | grep -oE '^(packages|shared)/[^/]+' || echo ".")

  # Run typechecker for the owning package
  if [ -f "$PACKAGE_DIR/tsconfig.json" ]; then
    if ! bun run --cwd "$PACKAGE_DIR" typecheck 2>&1; then
      echo "TYPECHECK FAILED in $PACKAGE_DIR" >&2
      FAILED=1
    fi
  else
    # Fall back to root typecheck
    if ! bun run typecheck 2>&1; then
      echo "TYPECHECK FAILED (root)" >&2
      FAILED=1
    fi
  fi

  # Run linter if configured (adapt to actual lint script name)
  if [ -f "$PACKAGE_DIR/package.json" ] && grep -q '"lint"' "$PACKAGE_DIR/package.json"; then
    if ! bun run --cwd "$PACKAGE_DIR" lint --fix "$FILE" 2>&1; then
      echo "LINT FAILED: $FILE" >&2
      FAILED=1
    fi
  fi
done

if [ "$FAILED" -ne 0 ]; then
  echo "One or more checks failed. Fix the errors above before continuing." >&2
  exit 2
fi

echo "All checks passed."
exit 0
