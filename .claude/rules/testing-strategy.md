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
