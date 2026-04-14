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
