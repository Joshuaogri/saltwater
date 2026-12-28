# BP27 Legal Processes — production Neon installation record

**Result:** PASS — installed in production Neon  
**Date:** 28 December 2026  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Source completion:** BP27 compact gameplay implementation was already complete on `main` on 10 December 2026. The earlier completion did not include Neon persistence. This record closes that installation gap.

## Production target

- Neon project: `misty-breeze-20463094` (Saltwater)
- Branch: `production` — `br-still-cloud-bdvaw8u4`
- Endpoint: `ep-rough-shadow-bdexbsy3`
- Database: `neondb`
- Region: AWS US East 2 (Ohio)

## Installed migrations

| Ledger | Version | Migration | Result |
|---|---:|---|---|
| Global | 23 | `bp27_legal_process_record_contract` | PASS |
| BP42 | 18 | `bp42_bp27_legal_player_grants` | PASS |

Global migration 0023 registers one restricted BP38 canonical record contract:

- Owner domain: `legal`
- Record type: `legal.referral`
- Schema version: 1
- Owner blueprint: BP-27
- Payload limit: 65,536 bytes
- Required payload: referral identity, case/person/offence references, source references, legal status, decision and charge references, disclosure references, BP28 court and exact filing references, and event history.
- Typed BP27 reference namespace: existing `bp27`, verified as BP-27-owned.

BP42 migration 0018 installs:

- 31 BP27 scoped player action and linked-record permissions.
- 8 BP38 canonical-record create/correct/find/list/read/source/reference/field permissions.
- 1 player gameplay command permission for legal processes.
- 0 hidden-truth grants.

## Runtime persistence implementation

- `runtime/bp27_legal_store.py` implements `PostgresBP27LegalStore` over the existing BP38 `PostgresRecordStore`.
- The player command interface reads, lists and saves BP27 referrals through the injected durable store.
- `runtime/application.py` composes BP27 with the same BP38 record store and BP42 authorizer used by the other canonical owners.
- Referral identity (case, person and offence) is immutable after creation; later progression is append-only canonical version history.
- The exact BP27 filing reference is stored and BP28 must present that same reference when receiving the filing.
- BP27 owns the referral and legal decision history; BP28 remains the owner of court proceedings, hearings, verdicts and orders.
- No source document or exhibit is copied into BP27; exact source references remain in the legal payload.

## Test evidence

- Original compact BP27 gameplay implementation: [run 48552608594](https://github.com/Joshuaogri/saltwater/actions/runs/48552608594).
- Durable BP27 disposable PostgreSQL migration and restart integration: [run 52322985214](https://github.com/Joshuaogri/saltwater/actions/runs/52322985214) — **16 tests passed**.
- The disposable run applied the BP38 canonical foundation and BP27 contract, installed BP42 through migration 0018, and verified legal referral create/decision/disclosure/file progression, restart restoration, immutable identity and exact BP28 filing reference.

## Production postflight

Guarded production installation: [workflow 52323798896](https://github.com/Joshuaogri/saltwater/actions/runs/52323798896) — **PASS**.

| Measure | Verified value |
|---|---:|
| Global migration | 23 |
| BP42 migration | 18 |
| BP27 record contracts | 1 |
| BP27 scoped player grants | 31 |
| BP38 canonical-record grants | 8 |
| BP27 player command grants | 1 |
| Hidden-truth grants | 0 |
| Production BP27 legal records seeded | 0 |
| Database bytes before install | 158,097,408 |
| Database bytes after install | 158,097,408 |
| Measured database growth | 0 |

## BP39 recovery evidence

The installer captured checkpoint `d2d52e8f-4834-46ca-8239-a286df1c5c88`. The BP39 domain-record manifest validator returned **PASS** and included the BP27 `legal.legal.referral` group with zero records. This confirms the new BP27 record type is included in registered-record recovery manifests without fabricating legal matters.

## Scope boundary

The compact BP27 gameplay workflow is complete and its durable referral persistence is installed. The broader BP17–BP44 formal catalogue has 10 BP27 criteria; features beyond the agreed compact baseline, such as full disclosure scheduling/redaction and summons/representation workflows, are not claimed as completed by this installation record.

**Final disposition:** BP27's compact gameplay implementation and production Neon persistence are installed and verified. The database is ready for actual in-game legal referrals; no production referral, charge or court proceeding was seeded.
