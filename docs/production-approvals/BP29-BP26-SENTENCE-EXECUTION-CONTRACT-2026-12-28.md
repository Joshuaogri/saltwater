# BP29 sentence-execution contract for BP26 custody transfer

**Approval reference:** `CHAT-AUTHORIZATION-2026-12-28-BP26-COMPLETE-INSTALL`  
**Scope:** Global migration 0021 only  
**Target:** Neon project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb`  
**Repository:** `Joshuaogri/saltwater`, `main`

## Purpose

Complete the BP26-to-BP29 corrections-transfer dependency in the fictional Saltwater game. BP26 must resolve a sentence execution from BP29's durable owner record rather than rely on an in-memory registry.

## Exact change

Apply `db/migrations/0021_bp29_sentence_execution_record_contract.sql`:

- Register owner domain `corrections`, record type `sentence.execution`, schema version 1, owned by BP-29.
- Require the complete BP29 sentence execution payload, including person, proceeding, court sentence, institution, status, admission/supervision/release references and event history.
- Mark the record restricted and source-backed with a 64 KiB payload ceiling.
- No table or column is added; the migration is a single contract registration and leaves the schema fingerprint unchanged.
- The BP29 resolver reads exact execution references through BP38 canonical records; BP26 does not write or alter BP29 records.

## Guardrails

- Verify exact Neon project, branch and database before applying.
- Read-only preflight must confirm global version 20, BP30 version 8, BP42 version 17, BP39 version 2, two BP26 contracts, one custody facility and four cells.
- Apply only migration 0021; global ledger advances to 21.
- Database growth ceiling: **1 MiB**.
- Verify the BP29 contract fields, ownership, source requirement and unchanged BP26/BP30/BP42/BP39 state after installation.
- Do not create sentence executions, court orders, admissions, custody episodes or people in production.
- No Vercel or Render operation is authorized or required.

This is fictional game data only.


## Installation result — verified

- GitHub Actions run `52309387769` passed both disposable PostgreSQL validation and guarded production installation.
- Global migration ledger advanced from 20 to **21**; migration `0021_bp29_sentence_execution_record_contract.sql` is recorded.
- Production database operation: `sw_core.database_operation.operation_id=24`, outcome `succeeded`.
- Recorded approval plan: `APPROVED:b8dd64004945acb0aa624b4728d8ed32cfdc75d71e5b519b86dda36e672b7f4b`.
- Database size before and after: 158,097,408 bytes; measured growth **0 bytes**.
- BP30 remains version 8; BP42 remains version 17; BP39 remains version 2.
- BP26 record contracts: 2; BP29 sentence-execution contracts: 1.
- Contract fields, BP-29 ownership, restricted sensitivity, 64 KiB ceiling and source requirement verified directly in production Neon.
- No custody episodes, corrections executions, court sentences or person records were seeded.
