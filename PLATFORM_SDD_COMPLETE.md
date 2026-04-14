# Platform — Software Design Document

**Version:** 1.3.0
**Status:** Authoritative — agents must follow this document exactly
**Changelog from 1.1.0:** See §24. Changelog.

---

## Table of Contents

1. [Overview](#1-overview)
2. [Design Principles](#2-design-principles)
3. [Repository Structure](#3-repository-structure)
4. [Technology Stack](#4-technology-stack)
5. [Architecture](#5-architecture)
6. [Shared Packages](#6-shared-packages)
7. [Auth Node](#7-auth-node)
8. [Platform Agent](#8-platform-agent)
9. [Browser Runtime](#9-browser-runtime)
10. [Platform SDK](#10-platform-sdk)
11. [Platform CLI](#11-platform-cli)
12. [Contracts](#12-contracts)
13. [Cryptographic Verification & Dissemination](#13-cryptographic-verification--dissemination)
14. [Authentication](#14-authentication)
15. [Networking](#15-networking)
16. [Data Layer (CRDTs, Encryption & Blobs)](#16-data-layer-crdts-encryption--blobs)
17. [Sync Protocol](#17-sync-protocol)
18. [Raft Consensus](#18-raft-consensus)
19. [S3 Streaming](#19-s3-streaming)
20. [Collaboration Hub — Overview](#20-collaboration-hub--overview)
21. [Collab Hub Service](#21-collab-hub-service)
22. [Media Forwarding (SFU)](#22-media-forwarding-sfu)
23. [Real-Time Pub/Sub (Live Document Editing)](#23-real-time-pubsub-live-document-editing)
24. [Session Management](#24-session-management)
25. [Collab Hub Discovery](#25-collab-hub-discovery)
26. [Collab SDK Extensions](#26-collab-sdk-extensions)
27. [Build Order](#27-build-order)
28. [Testing Requirements](#28-testing-requirements)
29. [Constraints and Rules](#29-constraints-and-rules)
30. [Changelog](#30-changelog)

---

## 1. Overview

A personal distributed computing platform. The user's devices form a private peer-to-peer network. All personal data lives locally on each device, syncs automatically via CRDTs, and is never routed through a third-party cloud.

### Core Proposition

- **Local-first**: every device holds a full replica of all data. The app works fully offline.
- **Browser-first**: the platform runs in the browser. No proprietary UI runtime is needed.
- **Contract-based**: all application logic is packaged as cryptographically signed `.contract` bundles.
- **Self-healing mesh**: auth infrastructure runs as a distributed Raft cluster, not a single server.
- **Privacy & Security**: the auth server handles identity only. Local databases are encrypted at rest using `multicypher`.
- **Collaboration**: real-time audio/video and live document awareness are served by a dedicated collab hub — a separate process that never touches Raft or identity storage.

### The Three-Part Architecture

```text
Browser (all platforms)                 Native Agent (desktop/mobile)
────────────────────────                ─────────────────────────────
cr-sqlite WASM + multicypher            libp2p full stack (TCP, QUIC)
Drizzle ORM                             mDNS + KadDHT discovery
Contract SharedWorker                   NAT hole punching
OPFS persistent storage                 Circuit relay
Platform SDK + Collab SDK               WebSocket bridge → localhost:3001
UI (any web framework)
```

The browser owns all data and all logic. The native agent is a network bridge. The collab hub is an optional real-time forwarding service for sessions requiring sub-second event delivery or audio/video conferencing.

> **Isolation note:** Contracts run as ES modules within the SharedWorker. They are logically isolated by `ScopedDB`, not process-sandboxed. Only install contracts from signers you explicitly trust. A future version may introduce Worker-per-contract for stronger sandboxing.

---

## 2. Design Principles

These principles are non-negotiable. Every implementation decision must comply.

1. **TypeScript everywhere.** No `.js` files in source. No JavaScript-only libraries if a typed alternative exists.
2. **Bun throughout.** No Node.js. All scripts, servers, and tooling run on Bun.
3. **Zod on all API boundaries.** Every external input is validated with a Zod schema before use.
4. **Drizzle for all SQL.** No raw SQL strings in application code except inside migrations and cr-sqlite-specific calls (`crsql_as_crr`, `crsql_changes`).
5. **Functional Error Handling.** Contracts and SDKs must return deterministic `Result<T, PlatformError>` types. Avoid throwing exceptions for expected failure states (validation, network, permissions) to prevent unhandled promise rejections and state corruption. All error values must use the typed `PlatformError` union defined in `shared/types`.
6. **No Docker.** All services run as Bun processes.
7. **Monorepo.** All packages in a single repository managed by Bun workspaces.
8. **Fail fast.** Invalid config, missing env vars, and failed startup steps must exit with code 1 and a clear error message.
9. **No silent failures.** Every caught error must be logged with context before being swallowed or rethrown.
10. **Contracts are isolated.** A contract can only access its own namespaced tables. Cross-contract data access goes through the ABI, never direct DB queries.
11. **Cryptographic verification before execution.** No contract bundle is loaded without passing signature and hash verification.
12. **Allowlist-driven state machine.** The Raft `StateMachine` may only write to explicitly registered tables. Any `WriteOperation` targeting an unregistered table is rejected before execution.
13. **Upgrade-only bundle dissemination.** When resolving a contract version mismatch with a peer, never apply a bundle with a lower semver than the currently loaded version.
14. **Collab hub never persists user data.** All session state is in-memory. The collab hub is a forwarder, not a store.

---

## 3. Repository Structure

```text
platform/
  packages/
    auth-node/            ← Raft auth cluster node + circuit relay
    platform-agent/       ← Desktop/server network bridge (Bun process)
    platform-browser/     ← Browser runtime (SharedWorker + cr-sqlite)
    platform-cli/         ← Contract build toolchain
    platform-sdk/         ← PlatformClient + PlatformCollabClient browser SDK
    collab-hub/           ← Real-time SFU + GossipSub relay (Bun process)
    contracts/
      auth/               ← Auth contract (users, devices, sessions)
      notes/              ← Reference notes contract
  shared/
    types/                ← Shared TypeScript interfaces and types (including PlatformError)
    crypto/               ← Ed25519, BIP39, hashing, certificate utilities
    validators/           ← Shared Zod schemas
    protocol/             ← libp2p protocol string constants
  package.json            ← Bun workspace root
  tsconfig.json           ← Base TypeScript config
```

Every package has its own `package.json`, `tsconfig.json` extending the root, and `src/index.ts`.

Package names in `package.json` must use the `@platform/` scope (e.g. `@platform/cli`, `@platform/sdk`, `@platform/collab-hub`). The `platform:host` and `platform:collab` import shims use this namespace.

---

## 4. Technology Stack

| Concern | Choice | Notes |
|---|---|---|
| Runtime | Bun | All environments except browser |
| Language | TypeScript | Strict mode, `exactOptionalPropertyTypes`, `noUncheckedIndexedAccess` |
| Browser DB | cr-sqlite WASM + `multicypher` + Drizzle | Custom build for OPFS encryption at rest |
| Server DB | cr-sqlite native + Drizzle | `bun:sqlite` + `.loadExtension()` |
| Sync | `crsql_changes` over libp2p streams | No custom conflict logic |
| ORM | `drizzle-orm` | Schema-as-code, migrations via `drizzle-kit` |
| Validation | Zod | All API and config boundaries |
| Functional States | `true-myth` or custom `Result` | For deterministic error handling in contracts |
| Auth | better-auth | Sessions, email, OAuth |
| Networking | libp2p (JS implementation) | `libp2p` npm package |
| Consensus | Raft | Custom implementation over libp2p |
| Crypto | `@noble/curves` + `@scure/bip39` + `@scure/bip32` | Ed25519 keys |
| Serialization | msgpack (`@msgpack/msgpack`) | All libp2p messages and collab signaling |
| HTTP | Hono | Auth node, platform agent, and collab hub HTTP |
| Worker API | Comlink | Browser SharedWorker ↔ UI communication |
| Backup | AWS S3 (`@aws-sdk/client-s3`) | WAL segments + snapshots |
| Build | `Bun.build` | Contract bundling — no esbuild dependency |
| Migrations | `drizzle-kit` | `bunx drizzle-kit generate` |
| WebRTC (SFU) | `node-datachannel` | Bun-compatible native WebRTC; handles DTLS/SRTP |
| Pub/Sub | `@chainsafe/libp2p-gossipsub` | GossipSub for ephemeral collab events |

---

## 5. Architecture

### System Diagram

```text
┌─────────────────────────────────────────────────────────────┐
│                     Browser (any)                            │
│                                                             │
│  ┌───────────────────────────────────────────────────────┐  │
│  │               Contract UIs (web apps)                  │  │
│  └────────────────────┬──────────────────────────────────┘  │
│           PlatformClient SDK (Comlink) + PlatformCollabClient│
│  ┌────────────────────▼──────────────────────────────────┐  │
│  │            SharedWorker (platform runtime)             │  │
│  │   ContractRegistry │ SyncManager │ ReactiveDB          │  │
│  │   cr-sqlite+crypto │ Drizzle ORM │ OPFS storage        │  │
│  └────────────────────┬──────────────────────────────────┘  │
│                       │ WebSocket ws://127.0.0.1:3001        │
└───────────────────────┼─────────────────────────────────────┘
                        │
┌───────────────────────▼─────────────────────────────────────┐
│              Platform Agent (Bun process)                    │
│   libp2p node: TCP, QUIC, mDNS, KadDHT, relay transport    │
│   WebSocket bridge: browser ↔ libp2p                        │
│   HTTP server: localhost:3000 (UI + contract serving)        │
└───────────────────────┬─────────────────────────────────────┘
                        │ libp2p (WebSocket/WebRTC/TCP/QUIC)
        ┌───────────────┴────────────────────────────┐
        │                                            │
┌───────▼─────────────────────────────┐   ┌─────────▼─────────────────────┐
│       Auth Node Mesh (3+ nodes)      │   │   Collab Hub (Bun process)    │
│                                      │   │                               │
│  ┌────────┐  Raft  ┌────────┐        │   │  SFU (node-datachannel)       │
│  │ node-1 │◄──────►│ node-2 │  ...   │   │  GossipSub relay              │
│  │ leader │        │follower│        │   │  SessionManager               │
│  └───┬────┘        └────────┘        │   │  AuthValidator                │
│      │ cr-sqlite mesh sync           │   │                               │
│      │ S3 snapshot + WAL             │   │  HTTP :4000  WS :4001         │
└──────┼───────────────────────────────┘   └───────────────────────────────┘
       │
       ▼
     AWS S3 (backup / provisioning)
```

### Request Flow

**Write (mutating contract call):**
1. UI calls `platform.call(contractId, method, args)` via SDK
2. SDK forwards to SharedWorker via Comlink
3. SharedWorker validates args against ABI
4. SharedWorker calls contract module method with scoped DB handle
5. Contract executes Drizzle query against its namespaced OPFS tables (encrypted at rest via multicypher)
6. cr-sqlite updates `crsql_changes` automatically
7. SyncManager detects new changes, notifies ReactiveDB (UI updates)
8. SyncManager sends changes to connected peers via agent bridge

**Auth write (device registration):**
1. Browser POSTs to auth node HTTP
2. Hono validates with Zod
3. better-auth verifies session
4. `WriteRouter.write(operation)` called
5. If leader: `raft.submit(operation)` → replicated to quorum → applied to state machine
6. If follower: forward to leader via libp2p stream → leader processes → returns result
7. Cert returned to browser, stored in OPFS

**Collab session (audio/video or live editing):**
1. Device A calls `collabClient.createSession({ contractId, mode, mediaEnabled: true })`
2. `PlatformCollabClient` discovers a collab hub via DHT or auth node directory
3. Hub validates device cert against auth node
4. Device A and B exchange SDP via hub HTTP + WebSocket signaling channel
5. WebRTC DTLS/SRTP media flows Browser A → Hub SFU → Browser B
6. Ephemeral events (cursors, presence) flow via GossipSub topics scoped to the session
7. All document mutations still travel the normal CRDT sync path (§17) — collab hub carries awareness only

---

## 6. Shared Packages

### `shared/types`

Exports all shared TypeScript interfaces. No runtime code — types only.

Required exports:

```typescript
// Functional Error Handling
export type Result<T, E = PlatformError> =
  | { ok: true; value: T }
  | { ok: false; error: E }

// Typed error union — never use raw Error in Result
export type PlatformError =
  | { code: 'VALIDATION_ERROR';    message: string; field?: string }
  | { code: 'NOT_FOUND';           message: string; id?: string }
  | { code: 'UNAUTHORIZED';        message: string }
  | { code: 'FORBIDDEN';           message: string }
  | { code: 'CRYPTO_ERROR';        message: string }
  | { code: 'NETWORK_ERROR';       message: string }
  | { code: 'STORAGE_ERROR';       message: string }
  | { code: 'CONTRACT_ERROR';      message: string; contractId?: string }
  | { code: 'VERSION_CONFLICT';    message: string; localVersion: string; remoteVersion: string }
  | { code: 'RAFT_ERROR';          message: string }
  | { code: 'SESSION_FULL';        message: string; hubUrl?: string }
  | { code: 'SESSION_NOT_FOUND';   message: string }
  | { code: 'MEDIA_ERROR';         message: string }
  | { code: 'INTERNAL_ERROR';      message: string }

// Identity
interface RootIdentity { publicKey: Uint8Array }
interface DeviceCertificate {
  payload:           Uint8Array   // encoded { devicePublicKey, capabilities, issuedAt, expiresAt }
  signature:         Uint8Array   // Ed25519 signature over payload
  identityPublicKey: Uint8Array   // root public key — the user's persistent ID
  expiresAt:         number
}
interface DeviceCapability {
  type:       'read' | 'write'
  contractId: string
  filter?:    Record<string, unknown>  // interpreted by contract ABI; opaque to the platform
}

// Contracts
interface ContractManifest {
  id:          string             // reverse-domain: 'dev.yourname.notes'
  version:     string             // semver
  abi:         ABIDefinition
  imports:     HostCapability[]
  permissions: string[]           // contract IDs this contract may call
  builtAt:     number
  integrity:   ContractIntegrity  // cryptographic verification block
}
interface ContractIntegrity {
  hashes: {
    worker:     string            // hex SHA-256 of worker.js
    schema:     string            // hex SHA-256 of schema.ts
    migrations: string            // hex SHA-256 of all SQL concatenated in filename order
    ui?:        string            // hex SHA-256 of ui/ files (path:hash sorted)
  }
  manifestHash:    string         // hex SHA-256 of canonical manifest JSON (without signature)
  signerPublicKey: string         // hex Ed25519 public key
  signature:       string         // hex Ed25519 signature over manifestHash
  signedAt:        number
}
interface ABIDefinition {
  functions: ABIFunction[]
  events:    ABIEvent[]
}
interface ABIFunction {
  name:    string
  input:   JSONSchema
  output:  JSONSchema
  mutates: boolean
}
interface ABIEvent {
  name:    string
  payload: JSONSchema
}

// cr-sqlite
interface CRSQLChange {
  table:      string
  pk:         Uint8Array
  cid:        string
  val:        unknown
  colVersion: number
  dbVersion:  number
  siteId:     Uint8Array
  cl:         number
  seq:        number
}

// Sync
interface SyncHandshake {
  contractId:      string
  siteId:          Uint8Array
  dbVersion:       number
  manifestHash:    string    // must match peer's loaded contract hash
  contractVersion: string    // semver — used to determine upgrade direction
}
interface SyncPayload {
  changes: CRSQLChange[]
  version: number
}

// Raft
type RaftRole = 'follower' | 'candidate' | 'leader'

// Semantic operations — the state machine only accepts operations targeting allowlisted tables.
interface WriteOperation {
  type:   'insert' | 'update' | 'delete'
  table:  string
  values: Record<string, unknown>
  where?: Record<string, unknown>
}
interface LogEntry {
  index:     number
  term:      number
  operation: WriteOperation
}
interface RaftState {
  currentTerm: number
  votedFor:    string | null
  commitIndex: number
  lastApplied: number
  role:        RaftRole
  leaderId:    string | null
}

// Collaboration
interface CollabSession {
  id:              string           // UUID
  contractId:      string
  creatorKey:      string           // hex Ed25519 device public key
  participantKeys: Set<string>      // allowed device public keys
  mode:            'open' | 'invite-only'
  inviteList:      string[]         // device public keys; meaningful in invite-only mode only
  createdAt:       number
  lastActivity:    number
  mediaEnabled:    boolean
  pubsubTopics:    string[]
}
interface CollabHubInfo {
  id:      string
  httpUrl: string
  wsUrl:   string
  load:    number   // 0.0–1.0
}
interface CreateSessionOpts {
  contractId:   string
  mode:         'open' | 'invite-only'
  inviteList?:  string[]
  mediaEnabled: boolean
}

// Collab ephemeral events (all msgpack-encoded, all carry senderCert for E2E auth)
type PresenceEvent = {
  type:        'presence'
  senderCert:  string       // base64 DeviceCertificate
  displayName: string
  color:       string       // hex, derived deterministically from device public key
  online:      boolean
  timestamp:   number
}
type CursorEvent = {
  type:        'cursor'
  senderCert:  string
  contractId:  string
  position:    Record<string, unknown>  // contract-defined; opaque to platform
  timestamp:   number
}
type SelectionEvent = {
  type:        'selection'
  senderCert:  string
  contractId:  string
  range:       Record<string, unknown>  // contract-defined; opaque to platform
  timestamp:   number
}
```

### `shared/crypto`

Exports all cryptographic utilities. No side effects on import.

Dependencies: `@noble/curves`, `@scure/bip39`, `@scure/bip32`, `@noble/hashes`, `@msgpack/msgpack`

Required exports:

```typescript
generateMnemonic(): string
identityFromMnemonic(mnemonic: string): RootIdentity
generateDeviceKeypair(): { privateKey: Uint8Array; publicKey: Uint8Array }
sign(data: Uint8Array, privateKey: Uint8Array): Uint8Array
verify(sig: Uint8Array, data: Uint8Array, publicKey: Uint8Array): boolean
issueDeviceCertificate(opts: {
  devicePublicKey: Uint8Array
  capabilities:    DeviceCapability[]
  signerKey:       Uint8Array         // root identity private key or server key
  expiresIn?:      number             // ms, default 365 days
}): DeviceCertificate
verifyCertificate(cert: DeviceCertificate, trustedKey: Uint8Array): boolean
encodeCert(cert: DeviceCertificate): string    // base64
decodeCert(encoded: string): DeviceCertificate
hashToPriority(peerId: string): number         // deterministic, used by Raft
peerIdToPublicKey(peerId: string): string      // hex
canonicalJSON(obj: unknown): string            // deterministic, sorted keys
signBundle(bundle: UnsignedContractBundle, privateKey: Uint8Array): Promise<ContractBundle>
verifyBundle(bundle: ContractBundle): Promise<Result<VerificationDetails>>
// Deterministic participant color for collab presence; clamped to 60–200 per channel
participantColor(devicePublicKey: Uint8Array): string
```

### `shared/validators`

Exports all shared Zod schemas. Every schema is paired with an inferred TypeScript type export.

Required exports:

```typescript
DevicePublicKeySchema   // hex Ed25519, min 64 chars
DeviceNameSchema        // string, 1–64 chars
ContractIdSchema        // reverse-domain format regex
RegisterDeviceSchema    // { devicePublicKey, deviceName }
RevokeDeviceSchema      // { deviceId: uuid }
WriteOperationSchema    // { type, table, values, where? }
LogEntrySchema          // { index, term, operation }
SyncHandshakeSchema
SyncPayloadSchema
ContractManifestSchema
ContractIntegritySchema
```

### `shared/protocol`

Exports only constants. No functions.

```typescript
export const PROTOCOLS = {
  RAFT:          '/auth-mesh/raft/1.0',
  WRITE:         '/auth-mesh/write/1.0',
  MESH_SYNC:     '/auth-mesh/crdt-sync/1.0',
  DEVICE_SYNC:   '/platform/crdt-sync/1.0',
  BLOB_SYNC:     '/platform/blob-sync/1.0',
  REGISTER:      '/platform/register/1.0',
  RELAY_AUTH:    '/platform/relay-auth/1.0',
  COLLAB_SIGNAL: '/platform/collab/signal/1.0',
  COLLAB_PUBSUB: '/platform/collab/pubsub/1.0',
} as const

export const RAFT = {
  ELECTION_TIMEOUT_MIN:     150,
  ELECTION_TIMEOUT_MAX:     300,
  HEARTBEAT_INTERVAL:        50,
  LEADER_TIMEOUT:        15_000,
  LOG_COMPACTION_THRESHOLD: 10_000,
} as const

export const SYNC = {
  WAL_UPLOAD_INTERVAL:      1_000,
  SNAPSHOT_EVERY_N:         1_000,
  RELAY_RESERVATION_TTL: 7_200_000,
  CRDT_COMPACTION_INTERVAL: 60_000,
} as const

export const COLLAB = {
  SESSION_TTL:             300_000,  // 5 min idle → reap
  AUTH_CACHE_TTL:           60_000,  // cert validation cache TTL
  MAX_CURSOR_RATE:              10,  // max cursor events per second per participant
  CURSOR_THROTTLE_WINDOW:    1_000,
} as const

export const AUTH_MESH_DHT_KEY  = '/platform/auth-nodes/1.0'
export const COLLAB_HUB_DHT_KEY = '/platform/collab-hubs/1.0'

// Tables the Raft StateMachine is permitted to write.
// Any WriteOperation.table not in this set is rejected immediately.
export const RAFT_ALLOWED_TABLES = new Set([
  'user', 'session', 'account', 'verification', 'devices', 'peerState',
] as const)
```

---

## 7. Auth Node

The auth node is a Bun process that runs as part of a Raft cluster. It handles identity only. It never stores or processes user contract data. The event loop must not be blocked during Raft consensus.

### Database Schema

All tables use `drizzle-orm/sqlite-core`. Migrations managed by `drizzle-kit`.

Tables marked as CRRs (call `crsql_as_crr` after migration): `user`, `session`, `account`, `verification`, `devices`, `peerState`

Tables NOT marked as CRRs (Raft manages directly): `raftLog`, `raftState`

```typescript
// better-auth managed — do not modify column names
const user = sqliteTable('user', {
  id:            text('id').primaryKey(),
  name:          text('name').notNull(),
  email:         text('email').notNull().unique(),
  emailVerified: integer('email_verified', { mode: 'boolean' }).notNull().default(false),
  image:         text('image'),
  createdAt:     integer('created_at', { mode: 'timestamp_ms' }).notNull(),
  updatedAt:     integer('updated_at', { mode: 'timestamp_ms' }).notNull(),
})
// session, account, verification — standard better-auth shapes

// Platform-specific
const devices = sqliteTable('devices', {
  id:        text('id').primaryKey(),           // UUID
  userId:    text('user_id').notNull(),
  publicKey: text('public_key').notNull(),      // hex Ed25519
  name:      text('name').notNull(),
  createdAt: integer('created_at', { mode: 'timestamp_ms' }).notNull(),
  revokedAt: integer('revoked_at', { mode: 'timestamp_ms' }),
  expiresAt: integer('expires_at', { mode: 'timestamp_ms' }).notNull(),
})

const peerState = sqliteTable('peerState', {
  nodeId:     text('node_id').primaryKey(),
  lastSeen:   integer('last_seen', { mode: 'timestamp_ms' }).notNull(),
  multiaddrs: text('multiaddrs').notNull(),     // JSON array
})

// Raft — not CRRs
const raftLog = sqliteTable('raftLog', {
  index:     integer('index').primaryKey(),
  term:      integer('term').notNull(),
  operation: text('operation').notNull(),       // JSON-serialized WriteOperation
})
const raftState = sqliteTable('raftState', {
  id:          integer('id').primaryKey().default(1),
  currentTerm: integer('current_term').notNull().default(0),
  votedFor:    text('voted_for'),
})
```

### libp2p Configuration

```typescript
transports:           [tcp(), webSockets()]
connectionEncryption: [noise()]
streamMuxers:         [yamux()]
peerDiscovery:        bootstrap({ list: config.bootstrapPeers })
services:             [identify(), dht({ mode: 'server' }), circuitRelayServer({
  reservations: {
    maxReservations:      1024,
    reservationTtl:       SYNC.RELAY_RESERVATION_TTL,
    defaultDurationLimit: 120_000,  // 2 min per routed connection; clients must reconnect
    defaultDataLimit:     BigInt(32 * 1024 * 1024),
  },
  reservationFilter: async (peerId) => {
    const hex = peerIdToPublicKey(peerId.toString())
    const device = await db.select().from(devices)
      .where(eq(devices.publicKey, hex)).get()
    return device != null && device.revokedAt == null
  },
})]
```

> **Relay duration note:** `defaultDurationLimit` of 2 minutes limits each individual proxied connection, not the reservation itself. The platform agent re-dials automatically. Browser-only clients must handle reconnection gracefully in `SyncManager`.

### Startup Sequence

Execute in this exact order. Any failure exits with code 1.

1. Load and validate config via Zod `ConfigSchema`
2. `NodeProvisioner.bootstrap()` — provision DB from S3 if `dbPath` does not exist
3. `initDatabase()` — open SQLite, load cr-sqlite extension, run migrations, call `crsql_as_crr`
4. `createAuthLibp2p()` — create and start libp2p node
5. `RaftNode.init()` — restore persistent state, register libp2p handler
6. `RaftNode.start()` — call `becomeFollower(currentTerm)` to start election timer
7. `WriteRouter` — wire to Raft node
8. `MeshSync` — wire to libp2p events
9. `S3Streamer` — wire to Raft `elected` and `committed` events
10. `buildHonoApp()` — assemble HTTP application with rate-limiting middleware
11. Start HTTP server on `config.HTTP_PORT`

### Config Schema

```typescript
const ConfigSchema = z.object({
  NODE_ID:         z.string().uuid(),
  DB_PATH:         z.string().default('./auth.db'),
  HTTP_PORT:       z.coerce.number().default(3000),
  TCP_PORT:        z.coerce.number().default(9000),
  PUBLIC_ADDRS:    z.string().transform(s => s.split(',')),
  // Empty string → empty array (not [''])
  BOOTSTRAP_PEERS: z.string().transform(s => s === '' ? [] : s.split(',')).default(''),
  PEER_ID_PATH:    z.string().default('./peer-id.bin'),
  S3_BUCKET:       z.string(),
  S3_REGION:       z.string(),
  AWS_ACCESS_KEY:  z.string(),
  AWS_SECRET_KEY:  z.string(),
  SMTP_HOST:       z.string(),
  SMTP_PORT:       z.coerce.number().default(587),
  SMTP_USER:       z.string(),
  SMTP_PASS:       z.string(),
})
```

### Rate Limiting

The Hono app must apply rate limiting middleware before all routes. Limits are per source IP. Use an in-memory sliding window. Do not add a dependency for this.

| Endpoint | Limit |
|---|---|
| `POST /sign-up/email` | 5 req / 15 min |
| `POST /sign-in/email` | 10 req / 15 min |
| `POST /api/devices/register` | 10 req / hour |
| All other routes | 300 req / min |

---

## 8. Platform Agent

A Bun process that runs as a background service on desktop and server. Its only purpose is to bridge the browser to the full libp2p network.

### Responsibilities

- Run a full libp2p node (TCP, QUIC, mDNS, KadDHT)
- Expose libp2p to the browser via a local WebSocket bridge on `127.0.0.1:3001`
- Serve the platform shell UI and contract UIs on `127.0.0.1:3000`
- Authenticate peers using device certificates before accepting connections
- Reserve a relay slot on the auth node mesh for when the browser needs it

### WebSocket Bridge Protocol

All messages are msgpack-encoded. The bridge only binds to `127.0.0.1` — never to `0.0.0.0`.

```typescript
type BridgeMessage =
  | { type: 'dial';   peerId: string; protocol: string; data: Uint8Array }
  | { type: 'data';   peerId: string; protocol: string; data: Uint8Array }
  | { type: 'peers';  peers: string[] }
  | { type: 'status'; connected: boolean; peerId: string; multiaddrs: string[] }
  | { type: 'error';  message: string }
```

On browser `dial`: `libp2p.dialProtocol(peerId, protocol)`, write `data`, read reply, send back to browser as `data` message.

On incoming libp2p stream: forward to browser as `data` message.

On `peer:connect` / `peer:disconnect`: send updated `peers` message to browser.

### HTTP Surface (localhost:3000)

```text
GET  /                    platform shell UI (dist/index.html)
GET  /platform/worker.js  compiled SharedWorker
GET  /contract/:id/*      contract ui/ directory
POST /api/contracts       receive .contract bundle, verify, load
GET  /api/contracts       list loaded contracts
```

### libp2p Configuration

```typescript
transports:           [tcp(), quic(), webSockets()]
connectionEncryption: [noise()]
streamMuxers:         [yamux()]
peerDiscovery:        [mdns(), kadDHT({ clientMode: false }), bootstrap({ list: relayAddrs })]
services:             [identify(), circuitRelayTransport()]
```

Relay addresses fetched from `GET https://auth.yourplatform.dev/api/relay/addrs` at startup.

### Config Schema

```typescript
const AgentConfigSchema = z.object({
  AUTH_SERVER:  z.string().url().default('https://auth.yourplatform.dev'),
  BRIDGE_PORT:  z.coerce.number().default(3001),
  HTTP_PORT:    z.coerce.number().default(3000),
  PEER_ID_PATH: z.string().default('./agent-peer-id.bin'),
  CERT_PATH:    z.string().default('./device-cert.bin'),
})
```

---

## 9. Browser Runtime

A SharedWorker that is the heart of the browser-side platform. It owns all data, runs all contracts, and manages sync.

### Why SharedWorker

A SharedWorker survives across tabs. All tabs share one DB connection, one cr-sqlite instance, one sync state. A Dedicated Worker would create separate DB connections per tab — not acceptable.

### Initialization Sequence

1. **Request Storage Persistence:** `await navigator.storage.persist()`. If `false`, emit a warning event to the UI that data may be evicted by the OS.
2. Open OPFS file handle: `navigator.storage.getDirectory()` → `getFileHandle('platform.db', { create: true })`.
3. Initialize cr-sqlite WASM with `multicypher`.
4. Retrieve Device Private Key from OPFS; derive the database encryption key using HKDF over the device Ed25519 private key. The key derivation must use a fixed info string: `"platform-db-encryption-key"`.
5. Open database on OPFS handle using `PRAGMA key = '<derived_key>';`.
6. Initialize Drizzle ORM.
7. Run platform migrations (trusted_signers, peer_state).
8. Verify device certificate validity. If invalid/missing, expose only the registration API.
9. Initialize `ContractRegistry` and `SyncManager`.
10. Expose full platform API via Comlink.

### Device Key Storage

The device private key (`device-key.bin`) is stored in OPFS. At first write, the key must be encrypted with a passphrase derived from the user's session token using PBKDF2 (minimum 200,000 iterations, SHA-256). The encrypted key is stored alongside a salt file `device-key.salt`. The plaintext key must never be written to OPFS.

On every load, the SharedWorker must request the passphrase from the UI before unlocking the key. If the user closes without providing it, the Worker operates in read-only registration-only mode.

### Contract Isolation

Contracts run as modules in the SharedWorker context — not in separate Workers. Isolation is enforced logically by `ScopedDB`.

> **Security note:** Logical isolation means a malicious contract module could, in principle, access `globalThis` to reach platform internals. Only load contracts from signers listed in your `TrustStore`. A future version will add per-contract Worker sandboxing.

**Table namespacing:** every contract table name is prefixed at registration time.

```text
Contract ID:   dev.yourname.notes
Table:         notes
Physical name: c__dev_yourname_notes__notes
```

**ScopedDB:** a proxy wrapping the Drizzle instance that:
- Automatically rewrites table references to use the prefixed physical name
- Throws if a contract attempts to access a table it does not own
- Exposes: `select`, `insert`, `update`, `delete`, `transaction`, `schema`

**CRR registration:** after running migrations, call `crsql_as_crr` for every contract table. This is idempotent — safe to call on every load.

### Platform Tables (not contract-owned)

```typescript
trustedSigners = sqliteTable('platform_trusted_signers', {
  publicKey: text('public_key').primaryKey(),
  name:      text('name').notNull(),
  trustedAt: integer('trusted_at', { mode: 'timestamp_ms' }).notNull(),
})

peerState = sqliteTable('platform_peer_state', {
  peerId:     text('peer_id').notNull(),
  contractId: text('contract_id').notNull(),
  dbVersion:  integer('db_version').notNull().default(0),
}, (t) => ({ pk: primaryKey({ columns: [t.peerId, t.contractId] }) }))
```

### Exposed API (via Comlink)

```typescript
interface PlatformWorkerAPI {
  // Contract management
  loadContract(bundle: ContractBundle):       Promise<Result<void>>
  unloadContract(contractId: string):         Promise<Result<void>>
  listContracts():                            Promise<Result<ContractManifest[]>>

  // Contract calls
  call<T>(contractId: string, method: string, args: unknown): Promise<Result<T>>

  // Blob Storage
  storeBlob(file: File): Promise<Result<string>>   // returns CID hash
  getBlob(cid: string):  Promise<Result<File>>

  // Reactive subscriptions (Comlink proxy)
  subscribe(contractId: string, callback: (data: unknown) => void): Promise<() => void>

  // Auth
  getDeviceCert():                            Promise<Result<DeviceCertificate | null>>
  storeDeviceCert(cert: DeviceCertificate):   Promise<Result<void>>

  // Trust
  trustSigner(publicKey: string, name: string): Promise<Result<void>>
  revokeTrust(publicKey: string):               Promise<Result<void>>
  listTrustedSigners():                         Promise<Result<TrustedSigner[]>>

  // Network
  getNetworkStatus(): Promise<Result<NetworkStatus>>

  // Collab (hub discovery only; heavy work runs in main thread via PlatformCollabClient)
  getCollabHubs():                                        Promise<Result<CollabHubInfo[]>>
  createCollabSession(opts: CreateSessionOpts):           Promise<Result<{ sessionId: string; hubUrl: string }>>
}
```

---

## 10. Platform SDK

A small typed library that contract UI authors import. Wraps the SharedWorker communication, enforcing the `Result<T, PlatformError>` type paradigm for clean UI state management.

### PlatformClient

```typescript
class PlatformClient {
  constructor()
  call<T>(contractId: string, method: string, args?: unknown): Promise<Result<T>>
  subscribe(contractId: string, callback: (data: unknown) => void): () => void
  getNetworkStatus(): Promise<Result<NetworkStatus>>
  listContracts(): Promise<Result<ContractManifest[]>>
  storeBlob(file: File): Promise<Result<string>>
  getBlob(cid: string): Promise<Result<File>>
}
```

Instantiates `new SharedWorker('/platform/worker.js', { type: 'module' })` internally. Wraps the port with Comlink `wrap()`.

### PlatformAuthClient

```typescript
class PlatformAuthClient {
  static signUp(email: string, password: string, name: string): Promise<Result<void>>
  static signIn(email: string, password: string): Promise<Result<void>>
  static signOut(): Promise<Result<void>>
  static getSession(): Promise<Result<Session | null>>
}
```

Uses `createAuthClient` from `better-auth/client` pointing to `https://auth.yourplatform.dev`. After successful sign-in or sign-up, automatically calls `POST /api/devices/register` with the device public key from OPFS.

### PlatformCollabClient

```typescript
class PlatformCollabClient {
  constructor(platform: PlatformClient)

  // Session lifecycle
  createSession(opts: CreateSessionOpts): Promise<Result<{ sessionId: string; hubUrl: string }>>
  joinSession(sessionId: string, hubUrl: string): Promise<Result<CollabSession>>
  leaveSession(sessionId: string): Promise<Result<void>>
  endSession(sessionId: string): Promise<Result<void>>   // creator only

  // Media (SFU)
  publishMedia(sessionId: string, stream: MediaStream): Promise<Result<void>>
  unpublishMedia(sessionId: string): Promise<Result<void>>
  subscribeMedia(sessionId: string, participantId: string): Promise<Result<MediaStream>>

  // Pub/Sub (GossipSub awareness)
  publishCursor(sessionId: string, contractId: string, position: Record<string, unknown>): void
  publishSelection(sessionId: string, contractId: string, range: Record<string, unknown>): void
  publishPresence(sessionId: string, online: boolean): void

  onCursor(sessionId: string, handler: (event: CursorEvent) => void): () => void
  onSelection(sessionId: string, handler: (event: SelectionEvent) => void): () => void
  onPresence(sessionId: string, handler: (event: PresenceEvent) => void): () => void
  onParticipantChange(sessionId: string, handler: (participants: Set<string>) => void): () => void
}
```

The heavy collab work (WebRTC, GossipSub) runs in the browser main thread via `PlatformCollabClient`. The SharedWorker handles hub discovery and session token management only.

### DeviceIdentity

```typescript
class DeviceIdentity {
  static initDevice(): Promise<Result<DeviceIdentity>>   // load or generate from OPFS
  get publicKey(): Uint8Array
  sign(data: Uint8Array): Uint8Array
}
```

Private key stored encrypted in OPFS at `device-key.bin` (with `device-key.salt`). Never leaves the device in plaintext.

---

## 11. Platform CLI

A Bun script invoked as `platform <command>`. Provides the contract build toolchain.

The CLI package is published as `@platform/cli`. Contracts import from `@platform/cli` in `platform.config.ts`.

### Commands

**`platform init <name>`** — scaffold a new contract directory with `src/schema.ts`, `src/contract.ts`, `platform.config.ts`, `drizzle.config.ts`.

**`platform keys generate [--output path]`** — generate an Ed25519 signing keypair. Encrypt private key with a passphrase before writing to disk. Print public key to stdout.

**`platform keys show [--key path]`** — print the public key of a stored signing keypair.

**`platform generate`** — run `bunx drizzle-kit generate`. Print generated migration files.

**`platform build`** — full build pipeline in this exact order:
1. Load `platform.config.ts`
2. Validate contract ID format with `ContractIdSchema`
3. Extract ABI from entry file using TypeScript compiler API (`ts-morph`)
4. Validate contract — exit 1 on any error, print warnings
5. Run `bunx drizzle-kit generate` if schema file is newer than latest migration
6. `Bun.build` entry file with `hostImportShimPlugin` and `collabImportShimPlugin`
7. Load signing key (path from config or `./platform-signing-key.json`)
8. `signBundle(unsignedBundle, privateKey)` — embed integrity block
9. Package into `.contract` (gzipped tar)
10. Print bundle path and size

**`platform verify <file.contract>`** — run `verifyBundle`. Print pass/fail with reason.

**`platform dev`** — watch `src/` for `.ts` file changes; on change run `platform build` then `platform deploy`.

**`platform deploy`** — read `.contract` from current directory, `POST localhost:3000/api/contracts`.

### ABI Extraction Rules

Uses `ts-morph` to parse the contract entry file.

- Every exported function declaration becomes an `ABIFunction`
- First parameter type → `input` JSON Schema; return type → `output` JSON Schema
- `mutates` is `false` if name starts with: `get`, `list`, `search`, `find`, `fetch`, `query`
- `mutates` is `true` otherwise
- JSDoc `@mutates true|false` overrides the inference
- Ambiguous names (`getOrCreate`, `findOrCreate`, `fetchOrInsert`, etc.) require `@mutates` — build **errors** if the tag is missing
- JSDoc `@emits EventName` adds to `events` array
- Functions with no JSDoc produce a warning, not an error

### Validation Rules

**Errors (build fails):**
- Contract source contains any of: `process.`, `Bun.`, `require(`, `import(`, `fetch(`, `XMLHttpRequest`, `WebSocket`, `navigator.`, `window.`, `document.`, `globalThis.`, `self.`, `eval(`, `Function(`, `new Function(`
- Contract ID does not match `ContractIdSchema`
- Version is not valid semver
- Signing key file not found
- Ambiguous function name missing `@mutates` tag
- `platform:collab` imported without `imports: ['collab']` in `platform.config.ts`

**Warnings (build continues):**
- Exported function has no JSDoc
- Declared import in `platform.config.ts` is unused in contract source

### `platform.config.ts` Format

```typescript
import { defineContract } from '@platform/cli'
import { schema } from './src/schema'

export default defineContract({
  id:          'dev.yourname.notes',
  version:     '1.0.0',
  schema,
  entry:       './src/contract.ts',
  signingKey:  './platform-signing-key.json',   // optional
  permissions: [],
  imports:     ['db', 'crypto', 'time', 'events'],
})
```

### Host Import Shims

The `hostImportShimPlugin` intercepts `platform:host` imports and the `collabImportShimPlugin` intercepts `platform:collab` imports. Both generate typed wrappers that communicate via the Worker message boundary.

```typescript
// platform:host — database, crypto, time, events
import { db, crypto, time, events } from 'platform:host'

// platform:collab — real-time awareness (requires imports: ['collab'])
import { usePresence, useCursors, useSelections } from 'platform:collab'
```

---

## 12. Contracts

A contract is the atomic unit of the platform. It is a self-contained bundle of schema, logic, migrations, and optionally a UI.

### Bundle Format

A `.contract` file is a gzipped tar archive:

```text
notes.contract (gzipped tar)
  manifest.json      ← ContractManifest (includes integrity block with signature)
  worker.js          ← Bun.build output — business logic
  schema.ts          ← Drizzle schema source
  migrations/
    0001_initial.sql
    0002_add_tags.sql
    meta/
      _journal.json
  ui/                ← optional — any static web app
    index.html
    app.js
```

### Contract Worker API

A contract module exports functions matching the declared ABI. Each function receives a `ScopedDB` handle as its second argument, injected by the platform at call time.

```typescript
export function create(
  input: { title: string; body: string; tags?: string[] },
  db:    ScopedDB<NotesSchema>
): Result<{ id: string }> {
  try {
    return { ok: true, value: { id: newId } }
  } catch (e) {
    return { ok: false, error: { code: 'CONTRACT_ERROR', message: 'Failed to create note', contractId: 'dev.yourname.notes' } }
  }
}

export function list(
  input: { tag?: string; limit?: number },
  db:    ScopedDB<NotesSchema>
): Result<Note[]> { ... }
```

### Cross-Contract Calls

A contract may call another contract's ABI if it has declared that contract ID in its `permissions` array. The platform routes the call through `ContractRegistry.call()` — never via direct DB access.

### Contract Loading

`ContractRegistry.loadContract(bundle)`:
1. Call `verifyOrReject(bundle)` — return `Result` error on any verification failure
2. Check signer public key against `TrustStore` — return `Result` error if not trusted
3. Run migrations against OPFS DB (scoped to contract's table prefix)
4. Call `crsql_as_crr` for each contract table
5. Dynamically import `worker.js` as a module
6. Store in registry map keyed by `manifest.id`
7. Return `{ ok: true, value: undefined }`

---

## 13. Cryptographic Verification & Dissemination

Every contract bundle is signed before distribution. Every peer verifies before loading.

### What Is Signed

The signature covers the `manifestHash` — a SHA-256 hash of the canonical (deterministic) JSON serialization of the manifest without the signature field.

The manifest contains `hashes` of each component:
- `worker`: SHA-256 of `worker.js` bytes
- `schema`: SHA-256 of `schema.ts` UTF-8 bytes
- `migrations`: SHA-256 of all migration SQL files concatenated in ascending filename order, separated by `\n---\n`
- `ui` (optional): SHA-256 of all UI files' `${path}:${hex-sha256-of-contents}` strings sorted by path and joined with `\n`

### Canonical JSON

Standard `JSON.stringify` is NOT deterministic across JS engines. Use `canonicalJSON` from `shared/crypto`: object keys sorted alphabetically and recursively, no whitespace, arrays preserve order.

### Verification Steps

`verifyBundle(bundle)` performs these checks in order. Any failure returns `{ ok: false, error: { code: 'CRYPTO_ERROR', message: string } }`:

1. Recompute `hashes.worker` — compare to `integrity.hashes.worker`
2. Recompute `hashes.schema` — compare to `integrity.hashes.schema`
3. Recompute `hashes.migrations` — compare to `integrity.hashes.migrations`
4. Recompute `hashes.ui` if present — compare to `integrity.hashes.ui`
5. Reconstruct unsigned manifest (without `signature`, `signerPublicKey`, `signedAt`)
6. Recompute `manifestHash` via `canonicalJSON` + SHA-256 — compare to `integrity.manifestHash`
7. Verify Ed25519 `signature` over `manifestHash` using `signerPublicKey`
8. Check `signerPublicKey` is in `TrustStore`

### Trust Store

Trusted signers are stored in `platform_trusted_signers`. Three sources of trust:
1. The device's own identity public key — always trusted
2. Explicit additions via `platform.trustSigner(publicKey, name)`
3. (Future) Platform curated registry

### Sync Hash Agreement & Bundle Dissemination

`SyncHandshake` includes both `manifestHash` and `contractVersion`. On receiving a handshake:

1. If `contractId` is not loaded locally → respond `{ action: 'request-bundle' }`.
2. If `manifestHash` does not match:
   - If `remoteVersion > localVersion` → respond `{ action: 'request-bundle' }`.
   - If `remoteVersion <= localVersion` → respond `{ action: 'send-bundle' }` and transmit your bundle. **Never downgrade.**
   - If versions are equal but hashes differ → abort sync, return `CRYPTO_ERROR`.
3. The receiving device runs `verifyBundle(bundle)`.
4. If valid and signer is trusted, load the worker, run new migrations, update `ContractRegistry`.
5. Re-initiate `SyncHandshake` and resume CRDT sync.

---

## 14. Authentication

### Device Identity Lifecycle

```text
1. User signs up / logs in via better-auth
2. Browser generates Ed25519 device keypair → encrypted and stored in OPFS
3. Browser POSTs device public key to auth node
4. Auth node issues DeviceCertificate (signed by server root key)
5. Certificate stored in OPFS
6. Certificate presented to all libp2p peers and collab hub on connection
7. Certificate automatically renewed 7 days before expiry
8. Compromised device revoked via DELETE /api/devices/:id
9. Revocation propagates via cr-sqlite mesh sync; collab hub re-validates within COLLAB.AUTH_CACHE_TTL
```

### better-auth Configuration

```typescript
betterAuth({
  database: drizzleAdapter(db, { provider: 'sqlite', schema }),
  emailAndPassword: {
    enabled:                  true,
    requireEmailVerification: true,
    password: { hash: Bun.password.hash, verify: Bun.password.verify },
  },
  hooks: {
    after: [{
      matcher: ctx => ctx.path === '/sign-in/email' || ctx.path === '/sign-up/email',
      handler: async ctx => {
        // Extract devicePublicKey + deviceName from request body
        // Issue certificate
        // Attach to response header X-Device-Cert
      },
    }],
  },
})
```

### User ID Determinism

User ID is derived from a hash of the normalized email address. This ensures concurrent sign-ups with the same email on different Raft nodes produce the same row ID, allowing cr-sqlite to merge them correctly.

```typescript
// Produces a 32-byte hex string (64 chars), used directly as the user ID.
// Do NOT truncate. better-auth must be configured to accept string IDs of
// arbitrary length, not UUID format.
const userId = await crypto.subtle.digest('SHA-256',
  new TextEncoder().encode(`user:${email.toLowerCase().trim()}`)
).then(buf => Buffer.from(buf).toString('hex'))
```

### Certificate Renewal

Called on every platform startup and every 24 hours while running.

```typescript
async function renewIfExpiringSoon(cert: DeviceCertificate): Promise<Result<DeviceCertificate>> {
  const sevenDaysMs = 7 * 24 * 60 * 60 * 1000
  if (cert.expiresAt - Date.now() > sevenDaysMs) return { ok: true, value: cert }
  // POST /api/devices/renew — auth node issues fresh cert with same public key and capabilities
  // Store new cert in OPFS and return it
}
```

If renewal fails (network unavailable), the platform continues with the existing cert and retries on next startup. If the cert is already expired, the platform drops to registration-only mode.

### Peer Authentication

On every new libp2p peer connection, the platform agent runs a certificate handshake:

1. Exchange `DeviceCertificate` via `PROTOCOLS.RELAY_AUTH` stream
2. Verify peer certificate signature against `cert.identityPublicKey`
3. Verify `cert.identityPublicKey` matches our own (same root identity)
4. Verify cert is not expired
5. Verify cert public key is not in revocation list
6. Reject connection if any check fails

---

## 15. Networking

### Connectivity Matrix

| Scenario | Transport |
|---|---|
| Same LAN, agent running | mDNS → TCP/QUIC direct |
| Same LAN, no agent | mDNS → WebRTC direct |
| Different networks, agent | QUIC + hole punching |
| Different networks, no agent | WebSocket → relay → WebRTC |
| Browser only, no agent ever | WebSocket → relay → WebRTC |
| Collab session (media) | Browser → WebRTC → Collab Hub SFU |
| Collab session (cursors) | Browser → GossipSub → Collab Hub → peers |

### libp2p Stack Per Environment

**Auth Node:** transports `tcp()`, `webSockets()` — announces DNS4 public addresses.

**Platform Agent:** transports `tcp()`, `quic()`, `webSockets()` — discovery `mdns()`, `kadDHT()`, `bootstrap(relayAddrs)` — services `circuitRelayTransport()`.

**Browser (via agent bridge):** transports `webSockets()`, `webRTC()`, `circuitRelayTransport()` — discovery `kadDHT({ clientMode: true })`, `bootstrap(relayAddrs)` — no TCP, no mDNS.

**Collab Hub:** transports `webSockets()` — services `gossipsub()` — announces on `COLLAB_HUB_DHT_KEY`.

### Circuit Relay

The auth node mesh runs `circuitRelayServer`. Only registered, non-revoked devices may obtain a reservation.

- `maxReservations`: 1024
- `reservationTtl`: 2 hours
- `defaultDurationLimit`: 2 minutes (per routed connection; clients must reconnect automatically)
- `defaultDataLimit`: 32 MB

### Auth Node Discovery

Auth nodes announce: `dht.provide(CID.parse(AUTH_MESH_DHT_KEY))`

Clients discover: `dht.findProviders(CID.parse(AUTH_MESH_DHT_KEY))` or `GET /api/mesh/peers` on any known auth node.

---

## 16. Data Layer (CRDTs, Encryption & Blobs)

### 16.1. Encryption at Rest

Because OPFS data is accessible to any process running under the user's OS profile, the primary database must be encrypted.
- The `cr-sqlite` WASM build includes the `multicypher` extension.
- The encryption key is derived from the device's Ed25519 private key via HKDF with info string `"platform-db-encryption-key"`.
- The device private key is itself encrypted with the user's session passphrase in OPFS. It is never written to OPFS in plaintext.
- SQLite is initialized with `PRAGMA key`.

### 16.2. Blob Storage (CAS)

cr-sqlite is highly inefficient for replicating large binary blobs (e.g., images, PDFs).
- **Storage:** Large assets stored in the OPFS directory structure, keyed by their SHA-256 hash (CID).
- **Database Link:** Contracts store the CID string in the SQLite table, not the file bytes.
- **Sync:** A background libp2p protocol (`PROTOCOLS.BLOB_SYNC`) handles negotiating and syncing missing blobs out-of-band from the `crsql_changes` stream.

**Blob Sync Protocol (`/platform/blob-sync/1.0`):**

```text
Initiator                         Responder
─────────────────────             ─────────────────────
Send WantList { cids: string[] }
                                  For each CID:
                                    If found: send BlobData { cid, bytes }
                                    If not found: send BlobNotFound { cid }
Send BlobData for any CIDs
the responder wanted back
```

Both sides derive their `WantList` by scanning all loaded contract tables for CID columns and checking which CIDs are missing from the local OPFS blob directory. The scan runs on `peer:connect` and after each CRDT sync.

### 16.3. CRDT Compaction

The `crsql_changes` table grows without bound as edits accumulate. The `SyncManager` runs a background compaction routine on the `SYNC.CRDT_COMPACTION_INTERVAL` schedule.

**Algorithm:**

1. Query `platform_peer_state` to find the minimum `dbVersion` acknowledged by any peer seen within the last 30 days.
2. `safeVersion = min(allPeerDbVersions)`
3. Execute: `DELETE FROM crsql_changes WHERE db_version <= ? AND cl > 1` — `cl > 1` targets tombstones and overwritten values only.
4. If `platform_peer_state` is empty, do not compact.

---

## 17. Sync Protocol

### Protocol: `/platform/crdt-sync/1.0`

Used between all platform peers (browser to browser via agent bridge, agent to agent).

**Handshake exchange:**

```text
Initiator                           Responder
─────────────────────               ─────────────────────
Send SyncHandshake
  { contractId, siteId,
    dbVersion, manifestHash,
    contractVersion }
                                    Compare manifestHash + contractVersion
                                    Apply dissemination logic (§13)
                                    Send SyncHandshake

Send SyncPayload                    Send SyncPayload
  { changes since peer's version,
    currentVersion }

Apply received changes              Apply received changes
Update peerState                    Update peerState
```

**Applying changes:** insert into `crsql_changes` virtual table. cr-sqlite handles merge automatically. Never modify received change rows.

**Triggering sync:**
1. On `peer:connect` via agent bridge — sync all loaded contracts
2. On local write completing — broadcast to all connected peers
3. Periodic background sync every 30 seconds

**Peer state tracking:**

```typescript
db.insert(peerState)
  .values({ peerId, contractId, dbVersion: receivedVersion })
  .onConflictDoUpdate({
    target: [peerState.peerId, peerState.contractId],
    set:    { dbVersion: receivedVersion },
  })
```

---

## 18. Raft Consensus

Used exclusively in the auth node mesh for write coordination.

### State

**Persistent** (stored in `raftLog` and `raftState`): `currentTerm`, `votedFor`, `log`

**Volatile** (reset on restart): `role`, `commitIndex`, `lastApplied`, `leaderId`

**Leader-only volatile**: `nextIndex: Map<string, number>`, `matchIndex: Map<string, number>`

### Timeouts

- Election timeout: random between `RAFT.ELECTION_TIMEOUT_MIN` and `RAFT.ELECTION_TIMEOUT_MAX` ms
- Heartbeat interval: `RAFT.HEARTBEAT_INTERVAL` ms
- Leader considered dead after `RAFT.LEADER_TIMEOUT` ms without heartbeat
- RPC timeout: 100ms

### Event Loop Management

All heavy payload serialization and signature verification within the Raft lifecycle must be offloaded to Bun `Worker` threads to keep the heartbeat loop unblocked.

### Election

1. Increment `currentTerm`, set `votedFor = nodeId`, transition to `candidate`
2. Send `RequestVote` to all peers concurrently
3. Majority grants before timeout → `becomeLeader()`
4. Receive `AppendEntries` with term >= current → `becomeFollower(term)`
5. Timeout with no majority → start new election

### Log Replication

1. Append entry to own log
2. Send `AppendEntries` to all followers
3. On success: update `matchIndex[peer]`, `nextIndex[peer]`
4. On failure: decrement `nextIndex[peer]`, retry
5. Advance `commitIndex` when `matchIndex[peer] >= N` for majority and `log[N].term === currentTerm`
6. Apply all committed entries to state machine

### State Machine

`StateMachine.apply(entry)`:
- Guard: `if entry.index <= lastApplied return`
- Guard: `if !RAFT_ALLOWED_TABLES.has(entry.operation.table) throw new Error('Rejected: table not in allowlist')`
- Execute `entry.operation` against SQLite via Drizzle inside a transaction
- Update `lastApplied = entry.index`

### Write Router

`WriteRouter.write(operation)`:
- If leader: call `raft.submit(operation)` directly
- If follower: dial leader via `PROTOCOLS.WRITE`, await result
- If `NOT_LEADER` response: update known leader, retry up to 3 times with 100ms backoff
- Return `{ ok: false, error: { code: 'RAFT_ERROR', message: 'Leader unavailable after 3 retries' } }` — do not throw

### `raft.submit(operation)`

- Returns `Result<void, PlatformError>` — `RAFT_ERROR` if not leader
- Appends entry, persists via `RaftStorage.appendLog()`
- Resolves when `commitIndex >= entry.index`

### Log Compaction

```typescript
async function compactLog(db: Database, safeIndex: number): Promise<void> {
  await db.delete(raftLog).where(lte(raftLog.index, safeIndex))
}
```

Called after each successful S3 snapshot with `safeIndex = raft.commitIndex` at snapshot time.

### Cluster Sizing

| Nodes | Tolerated failures | Quorum |
|---|---|---|
| 1 | 0 | 1 (dev only) |
| 3 | 1 | 2 |
| 5 | 2 | 3 |

---

## 19. S3 Streaming

Only the current Raft leader streams to S3. Streaming activates on `elected` event and deactivates on `new-leader` event.

### Snapshot

Triggered immediately on election and every `SYNC.SNAPSHOT_EVERY_N` committed log entries.

```typescript
const snapshot = sqlite.serialize()
await s3.send(new PutObjectCommand({
  Bucket: S3_BUCKET,
  Key:    'auth-mesh/snapshots/latest.db',
  Body:   snapshot,
  Metadata: {
    'log-index': String(raft.commitIndex),
    'timestamp': String(Date.now()),
  },
}))
await compactLog(db, raft.commitIndex)
```

### WAL Streaming

Poll `crsql_changes` every `SYNC.WAL_UPLOAD_INTERVAL` ms. Upload non-empty segments to `auth-mesh/wal/{dbVersion}.json`.

Each segment: `{ fromVersion, toVersion, changes, timestamp, nodeId }`

### Node Provisioning

`NodeProvisioner.bootstrap(dbPath, s3, raft)`:
1. If `dbPath` exists → return immediately
2. Download `auth-mesh/snapshots/latest.db`
3. Write to `dbPath`
4. Read `log-index` from snapshot metadata
5. List and sort all WAL segments with index > snapshot log-index
6. Apply each segment: `INSERT INTO crsql_changes VALUES (...)`
7. Call `raft.replayFrom(snapshotLogIndex)`

S3 unavailability must not crash the node. Log the error, skip provisioning, start fresh.

---

## 20. Collaboration Hub — Overview

### Why a Separate Service

The auth node runs Raft consensus with a strict event-loop budget. The heartbeat interval is 50ms. A single 1080p video forwarding burst can emit several megabytes in under 50ms. Co-locating media forwarding with Raft would trigger false leader timeouts and violate **Absolute Rule #8** (auth server must never proxy user data).

The collab hub is a separate Bun process. It may run on the same physical machine as an auth node but is always a separate OS process on a separate port.

### Responsibilities

| Concern | Owner |
|---|---|
| Identity & auth | Auth node mesh (unchanged) |
| Persistent document state | cr-sqlite + CRDT sync (unchanged) |
| Audio/video forwarding | Collab hub — SFU |
| Real-time ephemeral events (cursors, presence) | Collab hub — GossipSub |
| Session admission enforcement | Collab hub (validates cert against auth node) |

### What the Collab Hub Does NOT Do

- Store any document content or media persistently. All state is in-memory for the duration of a session.
- Decode or re-encode media. It is a packet forwarder only.
- Run Raft or participate in auth node consensus.
- Issue device certificates.

### Architecture Diagram

```text
                    Browser A                    Browser B
                 ┌────────────┐              ┌────────────┐
                 │ WebRTC     │              │ WebRTC     │
                 │ PeerConn   │              │ PeerConn   │
                 └─────┬──────┘              └──────┬─────┘
                       │  DTLS/SRTP                 │ DTLS/SRTP
              ┌────────▼────────────────────────────▼────────┐
              │              Collab Hub (Bun)                 │
              │                                               │
              │  ┌──────────────┐   ┌──────────────────────┐ │
              │  │   SFU        │   │  GossipSub Relay      │ │
              │  │ (node-dc)    │   │  /collab/{sessionId}  │ │
              │  │              │   │  /collab/{sid}/cursor │ │
              │  │ SessionTrack │   │  /collab/{sid}/signal │ │
              │  │ Registry     │   └──────────────────────┘ │
              │  └──────────────┘                             │
              │  SessionManager  │  AuthValidator             │
              └───────────┬──────────────────────────────────┘
                          │ HTTP  GET /api/devices/:id
                          ▼
                    Auth Node Mesh
                    (cert validation)
```

---

## 21. Collab Hub Service

### Package

```text
platform/packages/collab-hub/
  src/
    index.ts      ← entrypoint
    sfu.ts        ← SFU engine
    pubsub.ts     ← GossipSub relay
    sessions.ts   ← SessionManager
    auth.ts       ← AuthValidator
    config.ts     ← Zod ConfigSchema
  tests/
  package.json    ← @platform/collab-hub
  tsconfig.json
```

### Dependencies

| Concern | Package | Notes |
|---|---|---|
| WebRTC (SFU) | `node-datachannel` | Bun-compatible native WebRTC; handles DTLS/SRTP |
| Pub/Sub | `@chainsafe/libp2p-gossipsub` | GossipSub for ephemeral events |
| HTTP | `hono` | Session API, health endpoint |
| Crypto | `shared/crypto` | Certificate validation |
| Types | `shared/types` | `CollabSession`, `PlatformError`, etc. |

`node-datachannel` is the only native dependency. Bun's native addon support handles the build — no additional compilation step beyond `bun install`.

### Startup Sequence

Execute in this exact order. Any failure exits with code 1.

1. Load and validate config via Zod `CollabConfigSchema`
2. `AuthValidator.init()` — load auth node HTTP endpoint, verify reachability
3. Create libp2p node (WebSocket transport, GossipSub service)
4. `SessionManager.init()` — in-memory store, no persistence
5. `SFUEngine.init()` — initialize `node-datachannel` worker pool
6. `buildHonoApp()` — session API + health endpoint
7. Start HTTP server on `config.HTTP_PORT`
8. Start WebSocket signaling server on `config.WS_PORT`
9. Announce in DHT: `dht.provide(CID.parse(COLLAB_HUB_DHT_KEY))`

### Config Schema

```typescript
const CollabConfigSchema = z.object({
  HUB_ID:           z.string().uuid(),
  HTTP_PORT:        z.coerce.number().default(4000),
  WS_PORT:          z.coerce.number().default(4001),
  AUTH_SERVER:      z.string().url(),
  PEER_ID_PATH:     z.string().default('./collab-peer-id.bin'),
  MAX_PARTICIPANTS: z.coerce.number().default(500),
  MAX_SESSION_SIZE: z.coerce.number().default(50),
  SESSION_TTL:      z.coerce.number().default(300_000),
})
```

### HTTP Surface (port 4000)

All routes require `Authorization: Bearer <base64-device-cert>`. The hub validates the cert before processing any request.

```text
POST   /api/sessions                  create a new session
GET    /api/sessions/:id              get session metadata
DELETE /api/sessions/:id              end session (creator only)
GET    /api/sessions/:id/participants list participants
POST   /api/sessions/:id/join         join a session
POST   /api/sessions/:id/answer       SDP answer (WebRTC)
GET    /health                        liveness probe
```

### Rate Limiting

| Endpoint | Limit |
|---|---|
| `POST /api/sessions` | 10 req / hour per device |
| All other routes | 300 req / min per device |

---

## 22. Media Forwarding (SFU)

The SFU receives encoded audio/video tracks from each participant and forwards them to all others in the session. It does not decode, transcode, or mix streams.

### Why SFU, Not Mesh

In a full mesh, upload bandwidth scales as O(n-1) per participant. At 4+ participants on typical home connections this becomes the bottleneck. The SFU reduces each participant to one uplink to the hub.

### WebRTC Connection Lifecycle

```text
Browser                                      Collab Hub (node-datachannel)
───────                                      ─────────────────────────────
1. POST /api/sessions/:id/join
   → hub returns SDP offer

2. Browser creates RTCPeerConnection
   setRemoteDescription(offer)
   createAnswer()
   setLocalDescription(answer)
   POST /api/sessions/:id/answer { sdp }

3. ICE candidate exchange via WebSocket

4. DTLS handshake (node-datachannel)

5. Browser sends audio/video tracks
   hub registers as RemoteTrack

6. Hub forwards RemoteTrack packets
   to all other PeerConnections as LocalTrack
```

### SFU Engine

```typescript
interface TrackDescriptor {
  participantId: string      // device public key hex
  kind:          'audio' | 'video'
  track:         RTCTrackEvent['track']
}

class SFUEngine {
  addParticipant(sessionId: string, peerId: string, pc: RTCPeerConnection): TrackDescriptor[]
  removeParticipant(sessionId: string, peerId: string): void
  onTrack(sessionId: string, fromPeerId: string, track: TrackDescriptor): void
}
```

**Forwarding rule:** on new `RemoteTrack` from participant A, call `pc.addTrack(track)` on every other active `PeerConnection`. On disconnect, call `pc.removeTrack(sender)` on all peers.

**No buffering.** Packets are forwarded synchronously. Congested downstream sockets drop packets (UDP semantics). This is correct — buffering causes AV drift.

### Simulcast Support

Browsers send three spatial layers (low/medium/high) using WebRTC simulcast. The hub forwards the appropriate layer based on RTCP REMB feedback:

| Downstream REMB | Forwarded layer |
|---|---|
| < 200 kbps | low |
| 200–800 kbps | medium |
| > 800 kbps | high |

When `MAX_PARTICIPANTS` is reached, `POST /api/sessions/:id/join` returns HTTP 503. Clients discover an alternate hub via DHT and retry.

### WebSocket Signaling Channel

A persistent WebSocket on `WS_PORT` handles ICE candidate trickle and track change notifications. All messages are msgpack-encoded:

```typescript
type SignalingMessage =
  | { type: 'ice-candidate';    candidate: RTCIceCandidateInit; from: string }
  | { type: 'track-added';      participantId: string; kind: 'audio' | 'video' }
  | { type: 'track-removed';    participantId: string; kind: 'audio' | 'video' }
  | { type: 'participant-joined'; participantId: string; displayName: string }
  | { type: 'participant-left';   participantId: string }
  | { type: 'session-ended' }
  | { type: 'error'; code: string; message: string }
```

The WebSocket connection requires the same `Authorization: Bearer <cert>` as HTTP. The hub authenticates on WebSocket upgrade and binds the socket to the device's `participantId`.

---

## 23. Real-Time Pub/Sub (Live Document Editing)

Live document editing has two distinct layers:

| Layer | Mechanism | Persisted? |
|---|---|---|
| Mutations (inserts, updates, deletes) | cr-sqlite CRDT sync (§17) | Yes |
| Ephemeral awareness (cursors, selections, presence) | GossipSub via collab hub | No |

The collab hub does NOT replace the CRDT sync path. It only carries awareness events that would be stale by the time they reached a peer via the 30-second background sync.

### GossipSub Topics

```text
/platform/collab/{sessionId}/presence    ← who is online, display name, color
/platform/collab/{sessionId}/cursor      ← cursor position per participant
/platform/collab/{sessionId}/selection   ← text/cell selection ranges
/platform/collab/{sessionId}/signal      ← WebRTC signaling (ICE, SDP)
```

The hub acts as a GossipSub relay node — it forwards without interpreting.

### Ephemeral Message Types

All messages are msgpack-encoded and carry `senderCert` (base64 device cert) for end-to-end authentication. Recipients verify the cert before rendering the event. See `shared/types` for `PresenceEvent`, `CursorEvent`, `SelectionEvent` definitions.

### Publisher Admission

Before relaying any message on a `/platform/collab/{sessionId}/*` topic, the hub verifies:

1. The message carries a valid, non-expired `senderCert`
2. The `cert.identityPublicKey` is not in the revocation list (checked against auth node, cached for `COLLAB.AUTH_CACHE_TTL`)
3. The sender is a registered participant of that session

Messages failing any check are dropped and the peer's GossipSub score is penalized.

### Contract Integration

Contracts import from `platform:collab` (requires `imports: ['collab']` in `platform.config.ts`):

```typescript
import { usePresence, useCursors, useSelections } from 'platform:collab'

const { publish } = useCursors(sessionId)
publish({ line: 12, col: 4 })

const cursors = useCursors(sessionId)
// cursors: Map<participantId, CursorEvent>
```

### Participant Color Derivation

Colors are deterministic and not user-controlled (to avoid spoofing). Derived via `participantColor(devicePublicKey)` from `shared/crypto`:

```typescript
function participantColor(devicePublicKey: Uint8Array): string {
  const hash = sha256(devicePublicKey)
  const r = 60 + (hash[0]! % 141)
  const g = 60 + (hash[1]! % 141)
  const b = 60 + (hash[2]! % 141)
  return `#${r.toString(16).padStart(2,'0')}${g.toString(16).padStart(2,'0')}${b.toString(16).padStart(2,'0')}`
}
```

---

## 24. Session Management

A **session** is a temporary, named collaboration context. Sessions are in-memory only — they do not survive hub restarts.

### Session Lifecycle

```text
1. Device A: POST /api/sessions → { sessionId, joinUrl }
2. Device A shares sessionId out of band (contract call, QR code, etc.)
3. Device B: POST /api/sessions/:id/join → hub validates cert, checks invite list
   → hub adds B to participantKeys
   → hub sends 'participant-joined' to all WebSocket clients
4. Participants exchange media and/or pub/sub events
5. Device A: DELETE /api/sessions/:id (or TTL expires)
   → hub sends 'session-ended' to all WebSocket clients
   → hub closes all PeerConnections
   → hub unsubscribes all GossipSub topics
   → session removed from memory
```

### AuthValidator

```typescript
class AuthValidator {
  async validateCert(cert: DeviceCertificate): Promise<DeviceRecord> {
    // 1. verifyCertificate(cert, cert.identityPublicKey)
    // 2. if (cert.expiresAt < Date.now()) throw { code: 'UNAUTHORIZED' }
    // 3. GET {AUTH_SERVER}/api/devices?publicKey=<hex> — check revokedAt == null
    //    (result cached for COLLAB.AUTH_CACHE_TTL ms)
    // 4. Return device record
  }
}
```

If the auth node is unreachable, the hub rejects new session creation but allows existing sessions to continue for up to the cache TTL.

---

## 25. Collab Hub Discovery

### DHT Announcement

On startup:

```typescript
await libp2p.services.dht.provide(CID.parse(COLLAB_HUB_DHT_KEY))
```

### Client Discovery

```typescript
async function findCollabHubs(): Promise<string[]> {
  // 1. dht.findProviders(CID.parse(COLLAB_HUB_DHT_KEY))
  // 2. Resolve multiaddrs to HTTP addresses
  // 3. GET /health — filter to reachable hubs
  // 4. Return ordered by latency (lowest first)
}
```

Any auth node also optionally exposes:

```text
GET  /api/collab-hubs           → { hubs: CollabHubInfo[] }
POST /api/collab-hubs/register  → register hub (requires hub device cert)
```

### Load Balancing

`load = currentParticipants / MAX_PARTICIPANTS`. Clients pick the hub with the lowest `load`. Fall back to DHT if the auth node directory is unavailable.

---

## 26. Collab SDK Extensions

See §10 for `PlatformCollabClient` full API. Key behaviours:

- `createSession` discovers hubs via SharedWorker → `getCollabHubs()`, picks lowest-load hub, calls `POST /api/sessions`
- `joinSession` runs the WebRTC SDP offer/answer flow then opens the signaling WebSocket
- `publishCursor` / `publishSelection` are throttled to `COLLAB.MAX_CURSOR_RATE` events per second client-side before publishing to GossipSub
- `onCursor` / `onSelection` / `onPresence` handlers receive events from all other participants with `cert` pre-verified by the hub; recipients may optionally re-verify locally

---

## 27. Build Order

Phases must be executed in this exact order. Do not start a phase until all acceptance criteria of the prior phase pass.

| Phase | Package | Description |
|---|---|---|
| 0 | root | Monorepo bootstrap, workspace config, base tsconfig |
| 1 | shared/* | Types (including `PlatformError`, collab types), crypto, validators, protocol constants |
| 2 | auth-node | Database schema, cr-sqlite init, migrations, RaftStorage |
| 3 | auth-node | Raft: StateMachine (with allowlist guard), RaftNode, RaftTransport, WriteRouter |
| 4 | auth-node | HTTP: better-auth config, Hono routes, Zod validation, rate limiting |
| 5 | auth-node | libp2p: node creation, circuit relay, mesh sync, DHT announce |
| 6 | auth-node | S3: streamer, snapshots, WAL upload, NodeProvisioner, log compaction |
| 7 | auth-node | Entrypoint: config schema, startup sequence, health endpoint |
| 8 | platform-agent | libp2p node, WebSocket bridge, peer auth, HTTP server |
| 9 | platform-browser | OPFS DB, device key encryption, ContractRegistry, ScopedDB, SyncManager, SharedWorker |
| 10 | platform-sdk | PlatformClient, PlatformAuthClient, DeviceIdentity (with renewal) |
| 11 | platform-cli | ABI extractor, validator (full forbidden list + collab rule), bundler, signer, CLI commands |
| 12 | contracts/auth | Auth contract schema, logic, build |
| 13 | platform-agent | Shell UI: login, contract launcher, device management |
| 14 | collab-hub | AuthValidator, SessionManager, GossipSub relay |
| 15 | collab-hub | SFU engine: node-datachannel integration, track forwarding, simulcast |
| 16 | collab-hub | HTTP + WebSocket surface, rate limiting, hub registration |
| 17 | platform-sdk | PlatformCollabClient, collab SharedWorker extensions |
| 18 | platform-cli | `platform:collab` import shim, validator rule for `imports: ['collab']` |
| 19 | all | Integration tests: cluster, sync, auth flow, contract isolation, blob sync, collab |
| 20 | contracts/notes | Notes contract: schema, logic, UI, full test suite |

---

## 28. Testing Requirements

### Unit Tests

Every package must have a `tests/` directory. Run with `bun test`.

**`shared/crypto`:**
- `verifyCertificate(issueDeviceCertificate(...), rootKey)` → `true`
- Tampered certificate → `false`
- `verifyBundle(signBundle(bundle, key))` → `{ ok: true }`
- Tampered worker bytes → `{ ok: false }`
- `canonicalJSON` is stable across multiple calls with same input
- `participantColor` is deterministic; all channel values are in the 60–200 range

**`shared/types`:**
- All `PlatformError` code variants are present and narrowable via `code` discriminant

**`auth-node` Raft:**
- 3 in-process nodes elect exactly one leader
- Leader failure triggers new election within `ELECTION_TIMEOUT_MAX * 2` ms
- Entry submitted to leader appears on all followers before `submit` resolves
- Two nodes cannot both believe they are leader in the same term
- `NOT_LEADER` forwarding delivers write to actual leader
- `advanceCommitIndex` does not commit without majority
- `StateMachine.apply()` rejects `WriteOperation` targeting a table not in `RAFT_ALLOWED_TABLES`
- `compactLog` removes entries at or below `safeIndex` and no others

**`auth-node` DB:**
- Migrations are idempotent
- CRR tables appear in `crsql_master`
- `raftLog` and `raftState` do NOT appear in `crsql_master`
- `BOOTSTRAP_PEERS=''` produces an empty array (not `['']`)

**`platform-cli`:**
- ABI extraction correctly identifies `mutates: false` for `list*`, `get*`, `search*`
- ABI extraction correctly identifies `mutates: true` for `create*`, `update*`, `delete*`
- JSDoc `@mutates` override takes precedence
- Ambiguous name (`getOrCreate`) without `@mutates` tag → build error
- Forbidden API detection catches `process.env`, `Bun.file`, `fetch(`, `globalThis.`, `eval(`
- `platform:collab` import without `imports: ['collab']` → build error
- `verifyBundle(signBundle(bundle, key))` roundtrip passes

**`platform-browser`:**
- Bundle dissemination: remote `version > local` → requests bundle
- Bundle dissemination: remote `version <= local` → sends own bundle, does not downgrade
- Equal versions with mismatched hashes → aborts sync, returns `CRYPTO_ERROR`

**`collab-hub` SFU:**
- `SFUEngine.addParticipant` returns existing tracks to the new participant
- `SFUEngine.onTrack` forwards a new track to all existing participants (not the sender)
- `SFUEngine.removeParticipant` calls `removeTrack` on all remaining peers
- Simulcast layer selection: REMB < 200 kbps → low layer forwarded
- `AuthValidator.validateCert` returns `UNAUTHORIZED` for expired cert
- `AuthValidator.validateCert` returns `FORBIDDEN` for revoked device

**`collab-hub` sessions:**
- `POST /api/sessions` with invalid cert → 401
- `POST /api/sessions/:id/join` from non-invited device in invite-only session → 403
- Session with no participants and TTL exceeded → reaped by background cleanup
- Session creator calling `DELETE /api/sessions/:id` triggers `session-ended` to all WebSocket clients

### Integration Tests

**Cluster test:**
- Start 3 auth nodes in-process sharing no state
- Write user via leader → present on all followers
- Kill leader → new leader elected → writes resume
- Fresh node provisions from S3 → arrives at identical DB state
- Raft log compaction runs after snapshot → `raftLog` row count decreases

**Sync test** (Playwright, headless):
- Open two browser contexts (simulating two devices)
- Load notes contract in both
- Create note in context A → appears in context B within 5 seconds
- Edit in B while A is offline → reconnect → CRDT merge correct, no data lost
- Blob sync: store image in A → CID appears in B's OPFS blob directory within 10 seconds

**Auth flow test** (Playwright):
- Sign up → verify email → device certificate stored in OPFS
- Sign in on second browser → second device registered
- Revoke device 1 from device 2 → device 1 loses relay access within one sync cycle
- Cert within 7-day expiry window → renewal triggered on next startup

**Contract isolation test:**
- Contract A attempts to query Contract B's table → throws
- Contract A calls Contract B via ABI → succeeds if permissions declared

**Media test** (requires `node-datachannel`; `bun test --timeout 30000`):
- Two browser contexts join the same session
- Context A publishes a video track → context B's `subscribeMedia` emits a track within 3 seconds
- Context A leaves → context B receives `participant-left` SignalingMessage
- Mock RTCP REMB at 100 kbps → verify hub sends only low-layer packets

**Pub/Sub test** (Playwright, headless):
- Context A calls `publishCursor({ line: 5, col: 3 })` → context B's `onCursor` fires within 500ms
- Context B goes offline → context A's `onPresence` eventually fires with `online: false`
- Message from non-participant → dropped, not delivered to any client

**Session auth test:**
- Hub restart → in-progress sessions gone; clients receive connection error
- Auth node revokes a device mid-session → hub closes that participant's WebSocket and PeerConnection within `COLLAB.AUTH_CACHE_TTL`

### Acceptance Criteria Summary

- `bun test` passes with zero failures across all packages
- `bun run typecheck` passes with zero errors
- No test is flaky — suite must pass 3 consecutive runs
- Cluster test demonstrates no split brain across 100 election cycles
- Media round-trip latency < 200ms in the same-LAN scenario
- GossipSub cursor event delivery < 100ms p99 between two browser contexts on the same machine
- Hub gracefully handles `MAX_PARTICIPANTS` limit: 503 returned, existing sessions unaffected

---

## 29. Constraints and Rules

### Absolute Rules

These rules have no exceptions.

1. **Never store the root identity seed phrase.** It is typed by the user when adding a new device and discarded immediately after signing the device certificate.
2. **Never bind the agent bridge or UI server to `0.0.0.0`.** Always `127.0.0.1`.
3. **Never load a contract that fails verification.** `verifyOrReject` must be called before any contract code executes.
4. **Never mark `raftLog` or `raftState` as CRRs.** Raft manages these tables exclusively.
5. **Never write to the auth DB from an HTTP handler directly.** All writes go through `WriteRouter`.
6. **Never expose Drizzle ORM or SQLite handles across contract boundaries.** Only `ScopedDB` is passed to contract modules.
7. **Never use `JSON.stringify` for canonical hashing.** Use `canonicalJSON` from `shared/crypto`.
8. **The auth server must never store, proxy, or log user contract data.** Only identity tables.
9. **Never block the event loop in the Auth Node.** Heavy crypto must use worker threads to preserve Raft integrity.
10. **Never write the device private key to OPFS in plaintext.** Always encrypt with the user's passphrase before persisting.
11. **Never downgrade a loaded contract.** Bundle dissemination must check semver and refuse bundles with a lower version.
12. **Never execute a `WriteOperation` against a table not in `RAFT_ALLOWED_TABLES`.** The `StateMachine` must enforce this as a hard guard.
13. **Collab hub must never persist media or ephemeral events.** All session state is in-memory. No SQLite, no S3, no file writes for session data.
14. **Collab hub must never relay messages from non-participants.** Every message on a `/platform/collab/{sessionId}/*` topic must be validated against the session's `participantKeys` before forwarding.
15. **Collab hub must re-validate device certs against the auth node within `COLLAB.AUTH_CACHE_TTL`.** Stale cache entries must never survive longer than 60 seconds after a revocation propagates.

### Naming Conventions

- Table name prefix for contracts: `c__${contractId.replace(/[^a-z0-9]/gi, '_')}__${tableName}`
- libp2p protocol strings: lowercase, kebab-case, versioned — `/namespace/name/version`
- Zod schema names: PascalCase with `Schema` suffix — `RegisterDeviceSchema`
- Inferred types from Zod: PascalCase without suffix — `RegisterDevice`
- Environment variables: `SCREAMING_SNAKE_CASE`
- Files: `camelCase.ts` for modules, `kebab-case.ts` for scripts
- Package scope: `@platform/<name>` — used in `package.json` and import paths

### Error Handling

- All async operations in startup sequences: `try/catch` → log → `process.exit(1)`
- All contract logic and SDK interactions: return `Result<T, PlatformError>`. Avoid `throw`. Use the typed `PlatformError` union — never return raw `Error` objects.
- All Raft RPCs: catch network errors, return `{ ok: false, error: { code: 'RAFT_ERROR', ... } }`, do not throw up the call stack.
- All HTTP routes: global error handler returns `{ error: string }` — never expose stack traces.
- S3 operations: catch and log — never block the main path.
- `WriteRouter`: return `Result` on leader-unavailable — do not throw.
- Collab hub: `AuthValidator` cache misses on network failure → allow existing sessions, reject new ones.

---

## 30. Changelog

### v1.3.0 (from v1.2.0)

**New: Collaboration Hub (§20–26)**
- Added `collab-hub` package (`@platform/collab-hub`) providing SFU-based audio/video forwarding and GossipSub-based ephemeral event relay.
- Added `PlatformCollabClient` to `@platform/sdk` with full session, media, and pub/sub API.
- Added `platform:collab` host import shim; contracts must declare `imports: ['collab']`.
- Added collab types to `shared/types`: `CollabSession`, `CollabHubInfo`, `CreateSessionOpts`, `PresenceEvent`, `CursorEvent`, `SelectionEvent`.
- Added collab error codes to `PlatformError`: `SESSION_FULL`, `SESSION_NOT_FOUND`, `MEDIA_ERROR`.
- Added collab protocol constants to `shared/protocol`: `PROTOCOLS.COLLAB_SIGNAL`, `PROTOCOLS.COLLAB_PUBSUB`, `COLLAB_HUB_DHT_KEY`, `COLLAB` config block.
- Added `participantColor()` to `shared/crypto`.
- Added Absolute Rules 13, 14, 15 governing collab hub data handling.
- Updated system diagram, architecture overview, build order, and testing requirements.

### v1.2.0 (from v1.1.0)

**Bug fixes:**
- `BOOTSTRAP_PEERS` empty string now correctly transforms to `[]` instead of `['']` (§7).
- `AgentConfigSchema` `AUTH_SERVER` default contained a broken markdown hyperlink; corrected to a plain URL string (§8).
- User ID is now the full 64-character hex SHA-256, not truncated to 36 chars. Truncation did not produce a valid UUID and silently discarded entropy (§14).

**Security hardening:**
- Device private key storage in OPFS is now mandatory encrypted (PBKDF2 + salt). Elevated to Absolute Rule #10 (§9, §29).
- `StateMachine.apply()` now includes a table allowlist guard (`RAFT_ALLOWED_TABLES`) — Absolute Rule #12 (§18, §6).
- Contract forbidden API list extended: `globalThis.`, `self.`, `eval(`, `Function(`, `new Function(` (§11).
- Bundle dissemination is now upgrade-only; equal-version hash mismatches abort sync with `CRYPTO_ERROR` (§13, Principle #13).

**Specification gaps filled:**
- `PlatformError` typed union added; `Result<T, E>` defaults to `PlatformError` (§6).
- Blob sync protocol (`/platform/blob-sync/1.0`) fully specified (§16.2).
- CRDT compaction algorithm fully specified (§16.3).
- Certificate renewal mechanism fully specified: 7-day window, `renewIfExpiringSoon()`, fallback (§14).
- Raft log compaction: `compactLog()` called after each S3 snapshot (§18, §19).
- `SyncHandshake` extended with `contractVersion` field (§6, §13, §17).
- Relay 2-minute duration limit clarified: per-connection, not per-reservation (§7, §15).

**Clarifications:**
- Package scope `@platform/` established (§3, §11).
- `DeviceCapability.filter` semantics documented (§6).
- Rate limiting added to auth node HTTP surface (§7).
- Contract isolation disclosure added to §1 and §9.
