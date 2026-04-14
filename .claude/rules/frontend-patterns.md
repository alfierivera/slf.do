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
