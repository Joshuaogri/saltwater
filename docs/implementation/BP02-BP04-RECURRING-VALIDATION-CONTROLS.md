# BP02 / BP04 Recurring Validation Controls

Status: workflow control committed; runtime verification pending.

## Purpose

Prevent expensive geography package construction and the BP04 20,000-name stress acceptance from repeatedly blocking routine police-system integration. This changes validation scheduling, not the acceptance standard or production authority.

## BP04 20,000-name acceptance

- The persistent 20,000-name acceptance is opt-in on the PKG-001 disposable PostgreSQL workflow.
- It runs only for a manual `workflow_dispatch`; ordinary pushes skip it.
- The complete test remains available and unchanged. Run the workflow manually when BP04 naming SQL/runtime or the business seed dataset changes, or when explicitly conducting the BP04 stress acceptance.
- The routine workflow continues to run the smaller naming acceptance and the police-system integration checks.
- Do not weaken uniqueness, collision, transaction, identity, or latency assertions to make the stress test pass.

## BP02 geography package

The existing package lifecycle is retained and treated as the canonical reuse path:

1. The workflow restores the content-addressed Actions cache for the deterministic BP02 package and its manifest.
2. It recomputes source SHA-256 values for the geography source, identity map and property-world source. A cached package is reusable only when all three hashes match.
3. A matching package is checksum- and record-count-validated. The expensive full BP02 acceptance audit/package builder runs only when the cache is absent or invalid.
4. The importer validates the package checksum, release ID, source hashes and expected record counts before import.
5. The database release ledger is keyed by the immutable BP02 release ID and package checksum. An identical release returns `already_present`; a different package under the same release ID fails closed.
6. BP02 schema migrations have their own ordered, checksummed ledger. They do not rewrite the global migration ledger.

The package builder is a no-database-write operation. Import tests continue to target disposable PostgreSQL. Production Neon remains untouched unless the user separately approves a production import after receiving its size in MB.

## Operational rule

- Ordinary application/police-system changes must not trigger a geography rebuild unless they change a BP02 package input or its acceptance/build implementation.
- A geography source or BP02 acceptance change invalidates the package cache by design; the new package must be rebuilt and revalidated once.
- A repeated import of the same release must be a no-op. A changed package must never silently overwrite the accepted release.
- Cache eviction can still cause a package rebuild. The checksum/release-ledger controls make that rebuild safe and deterministic; they do not claim that GitHub Actions cache storage is permanent.

## Verification still required

The current workflow run predates the BP04 manual gate and is not evidence that the new gate has executed. A subsequent push run must show the BP04 stress step skipped, with the rest of the integration job continuing. A manual dispatch must still execute the full BP04 stress acceptance. BP02 cache hit and cache-miss paths must both be observed before marking this control fully verified.
