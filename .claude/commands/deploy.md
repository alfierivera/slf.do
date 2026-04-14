Deploy: $ARGUMENTS

Steps:

1. Confirm the current branch is not main/master. If it is, refuse and say:
   "Create a feature branch and open a PR instead."
2. Run: bun test
   Stop if any test fails. Do not proceed.
3. Run: bun run typecheck
   Stop if there are errors. Do not proceed.
4. Identify the deploy target from $ARGUMENTS:
   - "auth-node": deploy auth-node Bun process per SDD §7 startup sequence
   - "agent": deploy platform-agent per SDD §8
   - "collab-hub": deploy collab-hub per SDD §21 startup sequence
   - "contract <id>": run platform build then platform deploy for the named contract
5. Create a PR with a description of changes
6. Report the PR URL

If $ARGUMENTS contains "production":
7. Confirm CI is passing on the PR
8. Ask the user to confirm before merging: "Merge to main and deploy to production? (yes/no)"
9. After merge, report deploy status and monitor logs for 60 seconds
10. Report any errors observed during the monitoring window
