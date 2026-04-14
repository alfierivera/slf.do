#!/usr/bin/env bash
# Reads the proposed bash command from the CLAUDE_TOOL_INPUT env var (JSON)
# and blocks execution if it matches any dangerous pattern.

set -euo pipefail

INPUT="${CLAUDE_TOOL_INPUT:-}"
CMD=$(echo "$INPUT" | grep -o '"command":"[^"]*"' | head -1 | sed 's/"command":"//;s/"$//')

if [ -z "$CMD" ]; then
  exit 0
fi

block() {
  echo "BLOCKED: $1" >&2
  exit 2
}

# Rule 1: No rm -rf on wildcards or root/home paths
if echo "$CMD" | grep -qE 'rm\s+-[a-z]*r[a-z]*f|rm\s+-[a-z]*f[a-z]*r'; then
  if echo "$CMD" | grep -qE 'rm.*(\*|/\s*$|~\s*$|/tmp\s*$|/home\s*$|/root\s*$|/var\s*$|/etc\s*$|/usr\s*$)'; then
    block "Refusing rm -rf on root, home, or wildcard path: $CMD"
  fi
fi

# Rule 2: No direct push to main or master
if echo "$CMD" | grep -qE 'git\s+push\s+.*\s+(main|master)\s*$'; then
  block "Direct push to main/master is not allowed. Open a PR instead."
fi

# Rule 3: No DROP TABLE or DROP DATABASE without an explicit backup marker in the command
if echo "$CMD" | grep -qiE '(DROP\s+TABLE|DROP\s+DATABASE)'; then
  if ! echo "$CMD" | grep -qi 'backup\|dump\|snapshot'; then
    block "DROP TABLE/DATABASE detected without a preceding backup reference. Snapshot first."
  fi
fi

# Rule 4: No hardcoded secret patterns as command arguments
if echo "$CMD" | grep -qE '(AWS_SECRET|AWS_ACCESS_KEY|api_key|apikey|password|passwd|token)\s*=\s*[A-Za-z0-9/+]{10,}'; then
  block "Hardcoded secret detected in command arguments. Use environment variables instead."
fi

# Rule 5: No Node.js invocations (Bun only — see SDD Design Principle #2)
if echo "$CMD" | grep -qE '^node\s|[^a-z]node\s'; then
  block "The 'node' binary is not permitted. This project uses Bun exclusively (SDD §2, Principle 2)."
fi

# Rule 6: No npm (Bun only)
if echo "$CMD" | grep -qE '^npm\s|[^a-z]npm\s|^npx\s|[^a-z]npx\s'; then
  block "npm/npx is not permitted. Use 'bun' and 'bunx' instead (SDD §2, Principle 2)."
fi

# Rule 7: No Docker (SDD Design Principle #6)
if echo "$CMD" | grep -qE '^docker\s|^docker-compose\s'; then
  block "Docker is not permitted. All services run as Bun processes (SDD §2, Principle 6)."
fi

exit 0
