# Platform — AI Development Environment Setup

You are setting up the AI-driven development environment for the **Platform** project.
This file is project-specific. The authoritative design reference is `PLATFORM_SDD_COMPLETE.md`
(SDD v1.3.0). Every file you create must comply with it.

Follow each phase in order. Do not skip phases. Confirm completion of each phase before proceeding.

---

## Phase 0 — Detect Project State

Before doing anything else, run:

```bash
find . -maxdepth 3 -type f | grep -v ".git" | grep -v "SETUP_FULLSTACK_AI.md" | grep -v "PLATFORM_SDD_COMPLETE.md"
```

**If files are found**, proceed to Phase 1.

**If the directory is empty (or contains only setup/SDD files)**, stop and ask the user exactly this:

---

> No codebase found. Before scaffolding, confirm the following against the SDD:
>
> 1. **Bun version** — run `bun --version` and confirm it is installed. If not, install it from https://bun.sh
> 2. **Monorepo root** — should I scaffold at the current directory, or a subdirectory?
> 3. **Auth node bootstrap peers** — do you have existing auth node addresses, or is this a fresh cluster?
> 4. **S3 bucket** — do you have an S3 bucket provisioned for WAL/snapshots, or should I note it as TBD?
>
> I will scaffold the full monorepo structure from SDD §3 and then run setup against real code.

---

Once confirmed, scaffold in this exact order (matching SDD §27 Build Order, Phase 0):

```bash
# 1. Create monorepo root
mkdir -p platform && cd platform
echo '{ "name": "platform", "private": true, "workspaces": ["packages/*", "shared/*"] }' > package.json

# 2. Create all package directories from SDD §3
mkdir -p packages/auth-node/src packages/auth-node/tests
mkdir -p packages/platform-agent/src packages/platform-agent/tests
mkdir -p packages/platform-browser/src packages/platform-browser/tests
mkdir -p packages/platform-cli/src packages/platform-cli/tests
mkdir -p packages/platform-sdk/src packages/platform-sdk/tests
mkdir -p packages/collab-hub/src packages/collab-hub/tests
mkdir -p packages/contracts/auth/src packages/contracts/notes/src
mkdir -p shared/types/src shared/crypto/src shared/validators/src shared/protocol/src

# 3. Install Bun workspaces
bun install
```

Confirm `bun install` exits 0 before proceeding to Phase 1.

---

## Phase 1 — Understand the Project

Before creating any files, do the following:

1. Run `find . -type f | grep -v ".git" | grep -v "node_modules" | head -100` and read the output
2. Read `PLATFORM_SDD_COMPLETE.md` in full — this is the authoritative design document
3. Identify which packages exist and which are stubs (directories with no `src/index.ts` yet)
4. Check each `package.json` for the actual package name — confirm all use `@platform/` scope
5. Confirm Bun is the runtime: there must be no `package-lock.json` or `yarn.lock` in the repo
6. Note which packages have `tsconfig.json` extending the root config
7. Check for existing `.claude/` directory — if it exists, read its contents before creating anything

Store a mental model of:
- Which build phases (SDD §27) are complete vs. in progress
- Which shared packages exist and export correctly
- The current TypeScript strictness settings in `tsconfig.json`

---

## Phase 2 — Create the Knowledge Layer

### 2a. Create `CLAUDE.md` in the project root

```markdown
# Platform — Claude Code Context

> **Primary reference:** `PLATFORM_SDD_COMPLETE.md` (SDD v1.3.0). Read it before any task
> that touches architecture, protocols, data models, or security.

## What This Project Is

A personal distributed computing platform. The user's devices form a private P2P network.
All data lives locally, syncs via CRDTs, and never routes through third-party cloud.
Application logic ships as cryptographically signed `.contract` bundles.

## Stack (exact — do not substitute)

| Layer | Choice |
|---|---|
| Runtime | **Bun** — never Node.js |
| Language | **TypeScript** strict mode, `exactOptionalPropertyTypes`, `noUncheckedIndexedAccess` |
| Browser DB | cr-sqlite WASM + `multicypher` + Drizzle |
| Server DB | cr-sqlite native + Drizzle (`bun:sqlite`) |
| ORM | drizzle-orm — no raw SQL except in migrations and `crsql_*` calls |
| Validation | Zod — every external input, no exceptions |
| Error handling | `Result<T, PlatformError>` — never throw for expected errors |
| Auth | better-auth |
| Networking | libp2p (JS) |
| Consensus | Custom Raft over libp2p |
| Crypto | @noble/curves, @scure/bip39, @scure/bip32 |
| Serialization | msgpack (@msgpack/msgpack) |
| HTTP | Hono |
| Worker API | Comlink |
| Backup | AWS S3 |
| Build | Bun.build — no esbuild |
| WebRTC (SFU) | node-datachannel |
| Pub/Sub | @chainsafe/libp2p-gossipsub |

## Key Commands

```bash
bun install                          # install all workspace dependencies
bun test                             # run all tests
bun run typecheck                    # typecheck all packages
bunx drizzle-kit generate            # generate migrations (run inside a package)
platform build                       # build a contract bundle
platform deploy                      # deploy a contract to local agent
bun run --cwd packages/auth-node start    # start auth node
bun run --cwd packages/platform-agent start  # start platform agent
bun run --cwd packages/collab-hub start  # start collab hub
```

## Repo Structure

```
platform/
  packages/
    auth-node/       Raft auth cluster node + circuit relay (Bun process)
    platform-agent/  Desktop/server network bridge (Bun process)
    platform-browser/ Browser runtime (SharedWorker + cr-sqlite)
    platform-cli/    Contract build toolchain (platform <command>)
    platform-sdk/    PlatformClient + PlatformCollabClient browser SDK
    collab-hub/      Real-time SFU + GossipSub relay (Bun process)
    contracts/
      auth/          Auth contract (users, devices, sessions)
      notes/         Reference notes contract
  shared/
    types/           Shared TypeScript interfaces — no runtime code
    crypto/          Ed25519, BIP39, hashing, certificate utilities
    validators/      Shared Zod schemas
    protocol/        libp2p protocol string constants only
```

## Build Order

Phases must be completed in the order defined in SDD §27. Never start a phase until
all prior phases pass `bun test` and `bun run typecheck`. Current phase: **[update this]**.

## Conventions (from SDD §29)

- Table prefix for contracts: `c__{contractId.replace(/[^a-z0-9]/gi,'_')}__{tableName}`
- libp2p protocol strings: `/namespace/name/version` lowercase kebab-case
- Zod schema names: `PascalCaseSchema`; inferred types: `PascalCase` (no suffix)
- Env vars: `SCREAMING_SNAKE_CASE`
- Files: `camelCase.ts` for modules, `kebab-case.ts` for scripts
- Package scope: `@platform/<name>` in all `package.json` files

## Absolute Rules (never violate)

See SDD §29 for full list. Summary:
1. Never store the root identity seed phrase after signing
2. Never bind to `0.0.0.0` — always `127.0.0.1`
3. Never load a contract without `verifyOrReject` passing
4. Never mark `raftLog`/`raftState` as CRRs
5. Never write to auth DB from HTTP handler — use `WriteRouter`
6. Never pass Drizzle/SQLite handles across contract boundaries — use `ScopedDB`
7. Never use `JSON.stringify` for canonical hashing — use `canonicalJSON`
8. Auth server never stores/proxies user contract data
9. Never block the auth node event loop — offload heavy crypto to Worker threads
10. Never write device private key to OPFS in plaintext
11. Never downgrade a loaded contract
12. Never execute WriteOperation against a table not in `RAFT_ALLOWED_TABLES`
13. Collab hub never persists media or ephemeral events
14. Collab hub never relays messages from non-participants
15. Collab hub re-validates certs within `COLLAB.AUTH_CACHE_TTL`
```

### 2b. Create `.claude/rules/` directory with the following files

---

**`.claude/rules/api-conventions.md`**

```markdown
# API Conventions

## Auth Node HTTP (Hono, port 3000)

All routes validated with Zod before any logic runs. No exceptions.

Error response shape (always):
```json
{ "error": "Human-readable message" }
```
Never expose stack traces. Never expose internal error codes in HTTP responses.

Auth: `Authorization: Bearer <base64-device-cert>` on all protected routes.
Session validation via better-auth before any write operation.

All writes go through `WriteRouter.write(operation)` — never directly to SQLite.
`WriteRouter` returns `Result<void, PlatformError>` — never throws.

Rate limits (in-memory sliding window — no external dependency):
- POST /sign-up/email: 5 req / 15 min
- POST /sign-in/email: 10 req / 15 min
- POST /api/devices/register: 10 req / hour
- All other: 300 req / min

## Collab Hub HTTP (Hono, port 4000)

Same error shape and auth pattern as auth node.
All routes require `Authorization: Bearer <base64-device-cert>`.
Hub validates cert before processing any request via `AuthValidator.validateCert()`.
Cert validation results cached for `COLLAB.AUTH_CACHE_TTL` (60s) per device public key.

Rate limits:
- POST /api/sessions: 10 req / hour per device
- All other: 300 req / min per device

## Platform Agent HTTP (Hono, port 3000, localhost only)

Only bound to `127.0.0.1`. Never `0.0.0.0`.

## WebSocket Bridge Protocol

All messages msgpack-encoded (`@msgpack/msgpack`).
Bridge only binds to `127.0.0.1:3001`.
BridgeMessage is a discriminated union — always match on `type` field.

## Result<T, PlatformError> — the universal return type

Every function that can fail must return `Result<T, PlatformError>`.
`PlatformError` is a discriminated union keyed on `code`. Always use a typed code —
never return `{ ok: false, error: new Error('...') }`.

Valid error codes (from shared/types):
VALIDATION_ERROR, NOT_FOUND, UNAUTHORIZED, FORBIDDEN, CRYPTO_ERROR,
NETWORK_ERROR, STORAGE_ERROR, CONTRACT_ERROR, VERSION_CONFLICT,
RAFT_ERROR, SESSION_FULL, SESSION_NOT_FOUND, MEDIA_ERROR, INTERNAL_ERROR

## libp2p Protocol Strings

Always use constants from `shared/protocol` — never hardcode protocol strings.
Format: `/namespace/name/semver-version` — lowercase kebab-case.

## Raft Write Operations

WriteOperation targets only tables in `RAFT_ALLOWED_TABLES`:
user, session, account, verification, devices, peerState.
StateMachine.apply() hard-rejects any other table.
```

---

**`.claude/rules/frontend-patterns.md`**

```markdown
# Frontend Patterns

## SharedWorker Architecture

The SharedWorker is the heart of the browser platform. It owns all data.
Never create a Dedicated Worker for database access — that would create
separate DB connections per tab.

Expose the worker API via Comlink. All methods return `Promise<Result<T, PlatformError>>`.
UI code must handle both `ok: true` and `ok: false` branches — never assume success.

## PlatformClient Usage

```typescript
import { PlatformClient } from '@platform/sdk'
const platform = new PlatformClient()

const result = await platform.call<Note[]>('dev.yourname.notes', 'list', { limit: 20 })
if (!result.ok) {
  // handle result.error.code
  return
}
// use result.value
```

Never call the SharedWorker port directly. Always go through PlatformClient.

## PlatformCollabClient Usage

```typescript
import { PlatformCollabClient } from '@platform/sdk'
const collab = new PlatformCollabClient(platform)

// Heavy collab work (WebRTC, GossipSub) runs in the browser main thread.
// The SharedWorker only handles hub discovery and session tokens.
```

## Contract UI Pattern

Contract UIs import from `platform:host` (db, crypto, time, events) and
optionally `platform:collab` (requires `imports: ['collab']` in platform.config.ts).

Never import Node.js APIs, Bun APIs, or browser globals (fetch, navigator, window,
document, globalThis, self, eval, Function) inside contract source — the CLI
validator will reject the build.

## ScopedDB

Contracts receive a `ScopedDB` handle, not a raw Drizzle instance.
ScopedDB automatically prefixes table names and throws on cross-contract access.
Never pass Drizzle or SQLite handles across contract or module boundaries.

## State Management

Prefer reactive subscriptions via `platform.subscribe(contractId, callback)` over
polling. Subscriptions are Comlink proxies — remember to call the returned unsubscribe
function on component unmount.

## OPFS & Storage Persistence

Always call `navigator.storage.persist()` on startup. If it returns false, emit a
warning event to the UI — do not silently swallow it.

## Styling

Established by Claude Code setup (no convention found in scaffold):
Use Tailwind CSS utility classes for contract UIs. Avoid CSS-in-JS.
Use semantic HTML elements. All interactive elements must be keyboard accessible.

## Data Fetching

Use the reactive subscription pattern for live data. Use one-shot `platform.call()`
for mutations. Never use `fetch()` directly inside a contract — it is a forbidden API.
```

---

**`.claude/rules/testing-strategy.md`**

```markdown
# Testing Strategy

## Runner

`bun test` — all packages. No Jest, no Vitest.

## Required Tests Per Package (from SDD §28)

### shared/crypto
- verifyCertificate roundtrip: issue then verify → true
- Tampered certificate → false
- verifyBundle(signBundle(bundle, key)) → { ok: true }
- Tampered worker bytes → { ok: false }
- canonicalJSON is stable (same input, multiple calls)
- participantColor is deterministic and channels are 60–200

### shared/types
- All PlatformError code variants present and narrowable via discriminant

### auth-node Raft
- 3 in-process nodes elect exactly one leader
- Leader failure triggers new election within ELECTION_TIMEOUT_MAX * 2 ms
- Entry submitted to leader appears on all followers before submit resolves
- No split brain (two nodes believing they are leader in the same term)
- NOT_LEADER forwarding delivers write to actual leader
- advanceCommitIndex does not commit without majority
- StateMachine.apply() rejects WriteOperation with unlisted table
- compactLog removes entries ≤ safeIndex and no others

### auth-node DB
- Migrations are idempotent
- CRR tables appear in crsql_master
- raftLog and raftState do NOT appear in crsql_master
- BOOTSTRAP_PEERS='' produces [] not ['']

### platform-cli
- mutates: false inferred for list*, get*, search*
- mutates: true inferred for create*, update*, delete*
- @mutates JSDoc tag overrides inference
- Ambiguous name (getOrCreate) without @mutates → build error
- Forbidden APIs detected: process.env, Bun.file, fetch(, globalThis., eval(
- platform:collab import without imports: ['collab'] → build error
- verifyBundle(signBundle(bundle, key)) roundtrip passes

### platform-browser
- Remote version > local → requests bundle
- Remote version ≤ local → sends own bundle (no downgrade)
- Equal versions, mismatched hashes → CRYPTO_ERROR, aborts sync

### collab-hub SFU
- addParticipant returns existing tracks to new participant
- onTrack forwards to all existing participants, not the sender
- removeParticipant calls removeTrack on all remaining peers
- REMB < 200 kbps → low layer forwarded
- validateCert returns UNAUTHORIZED for expired cert
- validateCert returns FORBIDDEN for revoked device

### collab-hub sessions
- POST /api/sessions with invalid cert → 401
- POST /api/sessions/:id/join from non-invited device (invite-only) → 403
- TTL-expired session with 0 participants → reaped by background cleanup
- DELETE /api/sessions/:id triggers session-ended to all WebSocket clients

## Integration Tests

### Cluster test (in-process, 3 nodes)
- Write via leader → present on all followers
- Kill leader → new leader elected → writes resume
- Fresh node provisions from S3 → identical DB state
- Log compaction runs after snapshot → raftLog row count decreases

### Sync test (Playwright, headless)
- Note A in context A appears in context B within 5 seconds
- Offline edit in B → reconnect → CRDT merge correct, no data lost
- Blob sync: image in A → CID in B's OPFS within 10 seconds

### Auth flow test (Playwright)
- Sign up → email verify → cert in OPFS
- Second browser → second device registered
- Revoke device 1 → loses relay access within one sync cycle
- Cert within 7-day window → renewal on next startup

### Collab media test (bun test --timeout 30000)
- Context A publishes video → context B subscribeMedia emits track within 3s
- Context A leaves → context B receives participant-left
- REMB mock at 100 kbps → hub sends low-layer packets only

### Collab pub/sub test (Playwright)
- publishCursor in A → onCursor fires in B within 500ms
- B goes offline → A's onPresence fires with online: false
- Non-participant message → dropped, not delivered

## Acceptance Criteria

- bun test: zero failures, 3 consecutive clean runs (no flaky tests)
- bun run typecheck: zero errors
- Cluster: no split brain across 100 election cycles
- Media round-trip latency < 200ms (same LAN)
- GossipSub cursor delivery < 100ms p99 (same machine)
- Hub at MAX_PARTICIPANTS limit → 503, existing sessions unaffected

## New Feature Rule

Every new feature must ship with:
1. Unit tests for all business logic
2. Integration test covering the happy path
3. A negative test for the most likely failure mode

No feature merges with untested code.
```

---

**`.claude/rules/security-checklist.md`**

```markdown
# Security Checklist

Apply this checklist to every file before marking work complete.

## Identity & Keys

- [ ] Root identity seed phrase is NEVER stored, logged, or persisted anywhere
- [ ] Device private key is NEVER written to OPFS in plaintext — always PBKDF2-encrypted
- [ ] Encryption key derivation uses HKDF with fixed info string "platform-db-encryption-key"
- [ ] `DeviceIdentity.sign()` never exposes the private key across any boundary
- [ ] No secret values (AWS keys, tokens, passwords) appear as hardcoded literals — use env vars

## Network & Binding

- [ ] All servers (agent bridge, agent HTTP, collab hub) bind ONLY to `127.0.0.1`
- [ ] No server binds to `0.0.0.0` or `::`
- [ ] WebSocket bridge is never reachable from outside localhost

## Contract Security

- [ ] `verifyOrReject(bundle)` called BEFORE any contract code executes
- [ ] Signer public key verified against `TrustStore` before loading
- [ ] Contract source validated for forbidden APIs (process., Bun., fetch(, globalThis.,
      eval(, Function(, new Function(, self., navigator., window., document.)
- [ ] `platform:collab` import requires `imports: ['collab']` declaration
- [ ] ScopedDB used exclusively — no raw Drizzle/SQLite across contract boundaries

## Auth & Cryptography

- [ ] `canonicalJSON` from `shared/crypto` used for all hashing — never `JSON.stringify`
- [ ] Ed25519 signatures verified before trusting any message
- [ ] Certificate expiry checked on every peer connection and collab hub admission
- [ ] Revocation list checked within `COLLAB.AUTH_CACHE_TTL` (60s) for collab sessions
- [ ] better-auth session validated before every auth node write

## Raft & Database

- [ ] `WriteRouter` used for all auth DB writes — no direct SQLite from HTTP handlers
- [ ] `RAFT_ALLOWED_TABLES` enforced in `StateMachine.apply()` — hard guard, not soft
- [ ] `raftLog` and `raftState` never marked as CRRs
- [ ] HTTP error handler returns `{ error: string }` — no stack traces in responses
- [ ] No raw SQL strings in application code (only migrations and crsql_* calls)

## Collab Hub

- [ ] Collab hub never persists media bytes, cursor events, or session content
- [ ] All session state is in-memory — no SQLite, no S3, no file writes
- [ ] GossipSub messages validated: senderCert parsed, not expired, sender is a session participant
- [ ] Non-participant messages dropped and peer score penalized
- [ ] Session creator validated before DELETE /api/sessions/:id

## Error Handling

- [ ] All expected failures return `Result<T, PlatformError>` — no bare throws
- [ ] `PlatformError.code` is always a typed literal — never a generic string
- [ ] No `console.log` or debug statements left in committed code
- [ ] S3 failures caught and logged — never crash the main path
- [ ] Raft RPC failures return null/Result — never propagate up the call stack

## OWASP Reminders (relevant to this stack)

- Injection: Drizzle ORM parameterizes all queries — never concatenate user input into SQL
- Auth failure: every endpoint that mutates data validates the session first
- Sensitive data: no PII in logs, no secrets in error messages
- Broken access control: ScopedDB throws on cross-contract table access
- Security misconfiguration: `Fail fast` principle — invalid config exits with code 1
```

---

**`.claude/rules/git-workflow.md`**

```markdown
# Git Workflow

## Branch Naming

```
feat/<phase>-<short-description>     e.g. feat/phase-3-raft-state-machine
fix/<package>-<short-description>    e.g. fix/auth-node-bootstrap-peers-empty
chore/<short-description>            e.g. chore/update-drizzle-kit
```

## Commit Message Format

```
<type>(<scope>): <imperative short description>

[optional body: what and why, not how]

[optional footer: breaking changes, closes #issue]
```

Types: feat, fix, refactor, test, chore, docs
Scopes: auth-node, platform-agent, platform-browser, platform-sdk, platform-cli,
        collab-hub, shared/types, shared/crypto, shared/validators, shared/protocol,
        contracts/auth, contracts/notes

## PR Requirements

Before opening a PR:
- [ ] `bun test` passes (zero failures, 3 consecutive runs)
- [ ] `bun run typecheck` passes (zero errors)
- [ ] No `console.log` or debug statements
- [ ] No hardcoded secrets or env values
- [ ] Description explains what changed and why
- [ ] All acceptance criteria from SDD §28 that apply to changed packages pass

## Protected Branches

- `main`: no direct push — PR + CI passing required
- Never run `git push origin main` or `git push origin master` directly

## Build Order Discipline

When work spans multiple phases (SDD §27), each phase must have its own commit/PR.
Do not combine Phase 2 (auth-node DB) and Phase 3 (Raft) in a single PR.
This makes bisecting failures easier and preserves the phase gate contract.

## Migration Files

Never delete or modify existing migration files in `migrations/`.
To fix a migration error, create a new forward migration.
```

---

## Phase 3 — Create the Hook Layer

Create or update `.claude/settings.json`:

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "echo '{\"context\": \"Session started. Read CLAUDE.md and all .claude/rules/*.md files before any task. The authoritative design reference is PLATFORM_SDD_COMPLETE.md.\"}'"
          }
        ]
      }
    ],
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "bash .claude/hooks/bash-safety-check.sh"
          }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Write|Edit",
        "hooks": [
          {
            "type": "command",
            "command": "bash .claude/hooks/lint-and-typecheck.sh"
          },
          {
            "type": "prompt",
            "prompt": "Review the file that was just written. Check it against ALL of the following in order:\n1. .claude/rules/security-checklist.md — fail on any violation\n2. .claude/rules/api-conventions.md — for any server-side or protocol file\n3. .claude/rules/frontend-patterns.md — for any browser/contract/UI file\n4. The Result<T, PlatformError> rule: every fallible function must return a typed Result, never throw\n5. The Bun rule: no 'node' binary, no 'npm', no 'npx' — only 'bun' and 'bunx'\n6. The Drizzle rule: no raw SQL strings outside of migrations and crsql_ calls\nIf there are violations, list them with line numbers and fix them before continuing.\nIf the file is clean across all checks, respond with 'LGTM' and continue.",
            "timeout": 45
          }
        ]
      }
    ],
    "Stop": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "prompt",
            "prompt": "Before stopping, verify all of the following:\n1. All new or modified files have been linted and typechecked (bun run typecheck)\n2. All relevant tests from .claude/rules/testing-strategy.md have been written and pass (bun test)\n3. No console.log or debug statements remain in committed files\n4. No secrets, hardcoded tokens, or env values are in source code\n5. No Node.js APIs were used — only Bun\n6. All fallible functions return Result<T, PlatformError>, not raw throws\n7. The current build phase in CLAUDE.md is up to date\nIf any check fails, fix it. Do not stop until all pass.\nIf all pass, respond with 'Ready to stop.' followed by:\n- One sentence: what was completed\n- Current build phase (from SDD §27)\n- Any SDD acceptance criteria that now pass as a result of this work"
          }
        ]
      }
    ]
  }
}
```

### 3a. Create `.claude/hooks/bash-safety-check.sh`

```bash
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
```

After creating, run: `chmod +x .claude/hooks/bash-safety-check.sh`

### 3b. Create `.claude/hooks/lint-and-typecheck.sh`

```bash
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
```

After creating, run: `chmod +x .claude/hooks/lint-and-typecheck.sh`

---

## Phase 4 — Create the Slash Commands

Create the following files in `.claude/commands/`:

### `new-contract.md`

```markdown
Create a new Platform contract for: $ARGUMENTS

Follow SDD §12 exactly. Steps:

1. Read CLAUDE.md and .claude/rules/*.md
2. Read SDD §12 (Contracts) and §11 (Platform CLI) in full
3. Confirm the contract ID follows reverse-domain format (ContractIdSchema)
4. Scaffold the contract directory:
   - src/schema.ts — Drizzle table definitions (no raw SQL)
   - src/contract.ts — exported functions, each returning Result<T, PlatformError>
   - platform.config.ts — using defineContract from @platform/cli
   - drizzle.config.ts — pointing drizzle-kit at schema
5. Run: bunx drizzle-kit generate
6. Validate contract source against the forbidden API list:
   process., Bun., fetch(, globalThis., self., eval(, Function(, new Function(,
   navigator., window., document., XMLHttpRequest, WebSocket, import(, require(
7. Run: platform build
8. Run: platform verify <output.contract>
9. Write unit tests for all exported functions
10. Run: bun test
11. Run: bun run typecheck
12. Summarize: contract ID, exported functions, table names (with namespace prefix),
    test coverage, and bundle size
```

### `new-feature.md`

```markdown
Create a new fullstack feature for: $ARGUMENTS

Steps:

1. Read CLAUDE.md and .claude/rules/*.md
2. Identify which SDD build phase this feature belongs to (§27)
3. Confirm all prior phases pass bun test before touching this phase
4. Plan the implementation — list every file to create or modify with one-line reason
5. Implement shared package changes first (shared/types, shared/protocol, etc.)
6. Implement backend (auth-node, platform-agent, or collab-hub as appropriate)
   - All routes validated with Zod
   - All writes via WriteRouter (auth-node) or through appropriate channel
   - All fallible paths return Result<T, PlatformError>
7. Implement browser-side (platform-browser SharedWorker, platform-sdk)
   - No raw Drizzle/SQLite across boundaries — ScopedDB only
   - Comlink wrapping for all worker communication
8. Implement frontend / contract UI if applicable
9. Write unit tests per .claude/rules/testing-strategy.md
10. Write integration test covering the happy path
11. Run: bun test && bun run typecheck
12. Fix any failures — do not mark complete until both pass cleanly
13. Update the current build phase in CLAUDE.md
14. Summarize: files created/modified, test coverage, which SDD acceptance criteria now pass
```

### `build-contract.md`

```markdown
Build and verify the contract at: $ARGUMENTS

Steps:

1. If $ARGUMENTS is empty, look for platform.config.ts in the current directory
2. Read the contract source — validate against SDD §11 Validation Rules:
   - No forbidden APIs (process., Bun., fetch(, globalThis., self., eval(,
     Function(, new Function(, navigator., window., document.)
   - Contract ID matches ContractIdSchema (reverse-domain)
   - Version is valid semver
   - All exported functions return Result<T, PlatformError>
   - Ambiguous function names (getOrCreate, findOrCreate, etc.) have @mutates tag
   - If platform:collab is imported, imports: ['collab'] must be in platform.config.ts
3. Run: bunx drizzle-kit generate (if schema is newer than latest migration)
4. Run: platform build
5. Run: platform verify <output.contract>
6. Report bundle path, size, manifest hash, and signer public key
7. If the deploy flag is set or $ARGUMENTS contains 'deploy', run: platform deploy
```

### `review.md`

```markdown
Review for correctness, security, and SDD compliance: $ARGUMENTS

If $ARGUMENTS is empty, review all files changed since the last git commit.

Check in this order:

1. .claude/rules/security-checklist.md — every item, no exceptions
2. .claude/rules/api-conventions.md — for all server-side and protocol files
3. .claude/rules/frontend-patterns.md — for all browser, contract, and SDK files
4. SDD §29 Absolute Rules — all 15 rules
5. SDD Design Principles — all 14 principles
6. .claude/rules/testing-strategy.md — is the change tested per the required coverage?

Output a structured report:

## PASSED
[list each passing check]

## FAILED
[list each failing check with file:line and exact fix required]

## RECOMMENDED
[non-blocking improvements]

Automatically fix all FAILED items unless they require a product decision.
After fixing, re-run bun test and bun run typecheck and confirm both pass.
```

### `deploy.md`

```markdown
Deploy: $ARGUMENTS

Steps:

1. Confirm the current branch is not main/master. If it is, refuse and say:
   "Create a feature branch and open a PR instead."
2. Run: bun test
   Stop if any test fails. Do not proceed.
3. Run: bun run typecheck
   Stop if there are errors. Do not proceed.
4. Identify the deploy target from $ARGUMENTS:
   - "auth-node": deploy auth-node Bun process per SDD §7 startup sequence
   - "agent": deploy platform-agent per SDD §8
   - "collab-hub": deploy collab-hub per SDD §21 startup sequence
   - "contract <id>": run platform build then platform deploy for the named contract
5. Create a PR with a description of changes
6. Report the PR URL

If $ARGUMENTS contains "production":
7. Confirm CI is passing on the PR
8. Ask the user to confirm before merging: "Merge to main and deploy to production? (yes/no)"
9. After merge, report deploy status and monitor logs for 60 seconds
10. Report any errors observed during the monitoring window
```

### `debug.md`

```markdown
Debug the following issue: $ARGUMENTS

Steps:

1. Reproduce the issue:
   - If it's a test failure: run bun test and read the full output
   - If it's a runtime error: read the relevant logs or error message
   - If it's a type error: run bun run typecheck and read the output
2. Identify the root cause — trace it to the specific file and line
3. Cross-reference with PLATFORM_SDD_COMPLETE.md — is this a spec violation
   or an implementation bug?
4. Explain the cause clearly, including which SDD section is relevant
5. Propose a fix — state it explicitly before writing any code
6. Implement the fix
7. Verify the original issue no longer reproduces (re-run the failing test or command)
8. Check whether the fix touches any Absolute Rules (SDD §29) — if so, flag it
9. Add a regression test if one does not already exist
10. Run: bun test && bun run typecheck
11. Confirm both pass before marking debug complete
```

---

## Phase 5 — MCP Configuration

Merge the following into `.claude/settings.json` under `"mcpServers"`:

```json
{
  "mcpServers": {
    "github": {
      "type": "url",
      "url": "https://api.githubcopilot.com/mcp/",
      "note": "PR creation, issue tracking, CI status — used by /deploy command"
    },
    "context7": {
      "type": "url",
      "url": "https://mcp.context7.com/mcp",
      "note": "Live docs for libp2p, Drizzle, better-auth, Hono, Bun — prevents stale API usage"
    },
    "playwright": {
      "type": "command",
      "command": "bunx @playwright/mcp@latest",
      "note": "Run E2E sync tests, auth flow tests, and collab pub/sub tests directly"
    }
  }
}
```

Install Playwright MCP:
```bash
bun add -D @playwright/mcp
```

> **Note:** Use `bunx` not `npx` in the playwright command — this project uses Bun exclusively.

---

## Phase 6 — Validate the Setup

Run through this checklist and confirm each item. Fix any failures before proceeding.

### File existence checks
- [ ] `CLAUDE.md` exists with real project-specific content — no placeholder text
- [ ] `.claude/rules/api-conventions.md` exists with Platform-specific content
- [ ] `.claude/rules/frontend-patterns.md` exists with SharedWorker/ScopedDB patterns
- [ ] `.claude/rules/testing-strategy.md` exists with SDD §28 test cases
- [ ] `.claude/rules/security-checklist.md` exists with all 15 Absolute Rules
- [ ] `.claude/rules/git-workflow.md` exists with phase discipline rule
- [ ] `.claude/settings.json` exists with all four hook events
- [ ] `.claude/hooks/bash-safety-check.sh` exists and is executable
- [ ] `.claude/hooks/lint-and-typecheck.sh` exists and is executable
- [ ] All six slash commands exist in `.claude/commands/`

### Hook tests
- [ ] **Bash safety — Node.js block**: ask Claude to run `node index.js` — confirm it is blocked with "The 'node' binary is not permitted"
- [ ] **Bash safety — Docker block**: ask Claude to run `docker run ...` — confirm it is blocked
- [ ] **Bash safety — npm block**: ask Claude to run `npm install` — confirm it is blocked with "Use 'bun' instead"
- [ ] **Bash safety — main push block**: ask Claude to run `git push origin main` — confirm it is blocked
- [ ] **Bash safety — rm -rf block**: ask Claude to run `rm -rf /tmp/*` — confirm it is blocked
- [ ] **Lint hook**: introduce a TypeScript error in any `.ts` file, save it, confirm the hook catches and reports it
- [ ] **Stop hook**: confirm the stop prompt checks for Result<T,PlatformError> usage and bun test passing

### Command tests
- [ ] Run `/new-contract "dev.test.hello"` — confirm it follows all 12 steps and produces a valid `.contract` bundle
- [ ] Run `/review` — confirm it checks all 15 Absolute Rules and the SDD Design Principles
- [ ] Run `/build-contract` — confirm it runs the forbidden API check before building

### SDD compliance spot-check
- [ ] Ask Claude to write a function that calls `fetch()` inside a contract — confirm the validator blocks it
- [ ] Ask Claude to write a `WriteRouter` that throws instead of returning `Result` — confirm the PostToolUse hook catches it
- [ ] Ask Claude to add a `docker-compose.yml` — confirm the bash hook blocks the docker command and the review hook flags the file

Report results. Fix all failures.

---

## Phase 7 — Handoff Summary

When all phases are complete, output a summary containing:

### Files Created

| File | Description |
|---|---|
| `CLAUDE.md` | Project overview, stack, commands, conventions, and all 15 Absolute Rules |
| `.claude/rules/api-conventions.md` | WriteRouter, Result<T,PlatformError>, Zod, rate limits, error shapes |
| `.claude/rules/frontend-patterns.md` | SharedWorker, PlatformClient, ScopedDB, contract UI patterns |
| `.claude/rules/testing-strategy.md` | Full SDD §28 test requirements per package |
| `.claude/rules/security-checklist.md` | All 15 Absolute Rules as checklist + OWASP reminders |
| `.claude/rules/git-workflow.md` | Branch naming, commit format, phase discipline, migration rules |
| `.claude/settings.json` | SessionStart, PreToolUse, PostToolUse, Stop hooks + MCP servers |
| `.claude/hooks/bash-safety-check.sh` | Blocks node, npm/npx, docker, rm -rf, push to main, hardcoded secrets |
| `.claude/hooks/lint-and-typecheck.sh` | Per-file typecheck and lint on every write |
| `.claude/commands/new-contract.md` | Scaffolds and builds a contract per SDD §12 |
| `.claude/commands/new-feature.md` | Full fullstack feature following SDD build order |
| `.claude/commands/build-contract.md` | Validates, builds, and optionally deploys a contract |
| `.claude/commands/review.md` | Structured review against all SDD rules and principles |
| `.claude/commands/deploy.md` | Branch-safe deployment with CI gate |
| `.claude/commands/debug.md` | Root-cause debug with SDD cross-reference and regression test |

### Slash Commands

| Command | What It Does |
|---|---|
| `/new-contract <id>` | Scaffold, validate, build, and test a new contract per SDD §12 |
| `/new-feature <description>` | Implement a fullstack feature respecting SDD build order |
| `/build-contract [path]` | Validate forbidden APIs, run platform build, verify bundle |
| `/review [files]` | Check all 15 Absolute Rules, 14 Design Principles, and testing coverage |
| `/deploy [target]` | Branch-safe deploy with CI gate and production confirmation |
| `/debug <issue>` | Root-cause debug with SDD cross-reference and regression test |

### How Hooks Protect the Project

| Hook | Enforcement |
|---|---|
| **SessionStart** | Reminds Claude to read CLAUDE.md and all rules files before any task |
| **PreToolUse (Bash)** | Blocks: `node`, `npm`, `npx`, `docker`, `rm -rf` on dangerous paths, `git push origin main`, hardcoded secrets in args |
| **PostToolUse (Write/Edit)** | Runs typecheck + lint on every changed file; prompts Claude to review against security checklist, api-conventions, frontend-patterns, Result type rule, Bun rule, and Drizzle rule |
| **Stop** | Forces verification of tests, typecheck, no debug statements, no secrets, Bun-only APIs, Result types, and updated build phase in CLAUDE.md |

### MCP Tools Available

| Tool | Purpose |
|---|---|
| GitHub MCP | PR creation, CI status, issue linking — used by `/deploy` |
| Context7 | Live docs for libp2p, Drizzle, Hono, better-auth, Bun — prevents stale API calls |
| Playwright MCP | Run E2E tests (sync test, auth flow, collab pub/sub) and inspect failures directly |

### Recommended First Task

Run this to validate the full setup end-to-end:

```
/new-contract "dev.platform.hello"
```

This exercises: contract scaffolding → forbidden API validation → Drizzle migration → Bun.build → bundle verification → unit tests → typecheck — covering Phases 1, 11, 12, and 19 of the SDD build order in miniature.

---

## Notes for Claude Code

- The authoritative design reference is `PLATFORM_SDD_COMPLETE.md`. When in doubt, read it.
- Adapt everything to what actually exists in the repo. Generic content defeats the purpose.
- The build order in SDD §27 is a hard constraint — never skip phases.
- If a phase requires a tool that is not installed, install it with `bun add` (not `npm install`) and note it.
- If `.claude/settings.json` already exists, merge with it rather than overwriting.
- `bun` replaces `node`, `npm`, `npx`, and `yarn` everywhere in this project — the bash hook enforces this.
- Every fallible function returns `Result<T, PlatformError>` — the PostToolUse hook enforces this.
