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
