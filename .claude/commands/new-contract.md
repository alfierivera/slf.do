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
