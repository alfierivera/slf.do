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
all prior phases pass `bun test` and `bun run typecheck`. Current phase: **Phase 0 — Scaffolding complete, no package source yet**.

**Phase 0 test policy:** no source exists in any package, therefore no tests from
`.claude/rules/testing-strategy.md` are yet applicable. Each test block in that file
activates when its owning package enters implementation (see SDD §27 phase gates) —
e.g. the Raft election tests become required the moment `packages/auth-node/src/raft/`
gets its first module. `bun test` is expected to pass with zero test files at Phase 0.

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
