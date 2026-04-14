import { test, expect } from 'bun:test'

// Phase 0 sanity test — verifies the test runner is wired up.
// Per SDD §27 and CLAUDE.md Phase 0 test policy, package-level tests from
// .claude/rules/testing-strategy.md activate when each package enters implementation.
test('test runner is wired up', () => {
  expect(true).toBe(true)
})
