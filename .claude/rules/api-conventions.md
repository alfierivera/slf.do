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
