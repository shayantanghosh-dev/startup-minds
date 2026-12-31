# Production migration history

These two additions were applied to the existing StartupMinds Supabase project on 31 December 2026. Each runs transactional regression assertions; test writes are rolled back. They are an exact record of the applied production migrations, not a standalone fresh-install schema.

The deployed schema also has historical migrations 004–008, absent from this repository's earlier migration directory. Reconcile those migrations and validate a fresh isolated database before using the migration directory to recreate production; do not replay these files against an existing production database.

- Account access boundary and row-level security.
- RPC authorization, function permissions, and bounded analysis request rate.

Use Supabase's migration history as the production source of truth and preserve version identifiers. Never reuse another project's database. Restore/run rollback procedures only on a disposable database first. A reversible migration must retain the tightened access controls; do not simply disable them.