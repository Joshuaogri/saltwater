# BP22 production ledger fingerprint attestation

**Date:** 2026-12-27  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Neon target:** project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb`

## Why this record exists

Global migration 0014 (`bp22_crime_scene_record_contract`) is data-only and does not change the PostgreSQL catalogue. The global fingerprint function deliberately includes the complete versioned schema manifest in its hash payload. Therefore the same live catalogue produces different fingerprints under manifests 0013 and 0014.

The production diagnosis established:

- Manifest 0013 calculated fingerprint: `284445ed3240594a87ea73f94ef8031192b9797234c4f038255b28343ee00ec2`, matching the stored v13 fingerprint.
- Manifest 0014 calculated fingerprint: `ef6e55f540d00ea189e3a728de2c7d3d160829c9bb1b14f7ef4871030b5315d9`.
- The initial manual insertion of global ledger row v14 reused the v13 fingerprint. This was an operator error in the ledger metadata, not a schema change in migration 0014.

The global migration ledger has append-only update/delete protection. No trigger was disabled, no immutable row was updated or deleted, and no schema fingerprint was silently overwritten.

## Append-only correction

A separate immutable `sw_core.database_operation` verification record was appended:

- Operation ID: `16`
- Operation kind: `verification`
- Artifact: BP22 migration 0014 checksum `10790c1e428f94f428bb9631d581c6c47bb1ee8214852405c123c3a960cad6b6`, 1,955 bytes
- Approval reference: `APPROVED:BP22-FP-CORRECTION:v14:284445ed3240594a87ea73f94ef8031192b9797234c4f038255b28343ee00ec2:ef6e55f540d00ea189e3a728de2c7d3d160829c9bb1b14f7ef4871030b5315d9`
- Outcome: `succeeded`

The original BP22 migration audit record remains separately preserved as operation ID `15`. BP42 migration 0012 is recorded as operation ID `17`.

`scripts/fresh_migrate.py` now recognizes this correction only when all exact conditions match: production project and branch, v14 migration identity and checksums, the original migration audit record, the BP22 contract row, BP39 ledger v1, the append-only correction record, and the manifest-0014 live fingerprint. Any other mismatch remains a hard failure.

## Verification

- Production preflight after the correction: GitHub Actions run [52156516107](https://github.com/Joshuaogri/saltwater/actions/runs/52156516107) passed. It reported 14 applied global migrations, no pending global migrations, and verified checksums, manifest hashes and the live PostgreSQL catalogue fingerprint.
- Final BP22/BP39/BP42 production postflight: GitHub Actions run [52157393839](https://github.com/Joshuaogri/saltwater/actions/runs/52157393839) passed, including BP22 contract verification, full BP42 owner verification, BP22 grant inventory, BP39 ledger verification, and the live BP22 owner-checkpoint acceptance. The separate read-only parity workflow [run 52157393991](https://github.com/Joshuaogri/saltwater/actions/runs/52157393991) also passed.

The live BP22 checkpoint acceptance is checkpoint `1a6662b9-13ab-4748-9ebb-15202a14669c`. Its BP22 owner digest, event linkage and version-chain checks passed. The overall BP39 checkpoint's separate `business_minimum` gate remains failed because the BP04 business registry is currently empty; that independent world-population requirement is not part of the BP22 migration or fingerprint correction.

This is an append-only audit attestation for a manifest-version-specific fingerprint correction. It does not change application tables, BP22 scene records, or the immutable migration ledger rows.
