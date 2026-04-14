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
