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
