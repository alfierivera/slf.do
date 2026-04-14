Build and verify the contract at: $ARGUMENTS

Steps:

1. If $ARGUMENTS is empty, look for platform.config.ts in the current directory
2. Read the contract source — validate against SDD §11 Validation Rules:
   - No forbidden APIs (process., Bun., fetch(, globalThis., self., eval(,
     Function(, new Function(, navigator., window., document.)
   - Contract ID matches ContractIdSchema (reverse-domain)
   - Version is valid semver
   - All exported functions return Result<T, PlatformError>
   - Ambiguous function names (getOrCreate, findOrCreate, etc.) have @mutates tag
   - If platform:collab is imported, imports: ['collab'] must be in platform.config.ts
3. Run: bunx drizzle-kit generate (if schema is newer than latest migration)
4. Run: platform build
5. Run: platform verify <output.contract>
6. Report bundle path, size, manifest hash, and signer public key
7. If the deploy flag is set or $ARGUMENTS contains 'deploy', run: platform deploy
