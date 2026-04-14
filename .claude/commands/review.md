Review for correctness, security, and SDD compliance: $ARGUMENTS

If $ARGUMENTS is empty, review all files changed since the last git commit.

Check in this order:

1. .claude/rules/security-checklist.md — every item, no exceptions
2. .claude/rules/api-conventions.md — for all server-side and protocol files
3. .claude/rules/frontend-patterns.md — for all browser, contract, and SDK files
4. SDD §29 Absolute Rules — all 15 rules
5. SDD Design Principles — all 14 principles
6. .claude/rules/testing-strategy.md — is the change tested per the required coverage?

Output a structured report:

## PASSED
[list each passing check]

## FAILED
[list each failing check with file:line and exact fix required]

## RECOMMENDED
[non-blocking improvements]

Automatically fix all FAILED items unless they require a product decision.
After fixing, re-run bun test and bun run typecheck and confirm both pass.
