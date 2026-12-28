# BP26 / BP30 — opening-world custody authority delegation

**Approval reference:** `CHAT-AUTHORIZATION-2026-12-28-BP26-COMPLETE-INSTALL`  
**Scope:** BP30 owner migration 0008 only  
**Target:** Neon project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb`  
**Repository:** `Joshuaogri/saltwater`, `main`

## Purpose

Complete the BP26 detention-authority dependency in the fictional Saltwater game. The user has authorized completing BP26 and installing its required production dependencies. The existing Simulation Director actor is used as the in-game NPC authority; no human officer or real-world authority is represented.

## Approved game-world delegation

The existing actor `npc-director:main` receives two narrowly scoped, non-subdelegable BP30 decisions from the game-world creator:

1. `custody_detention` — approve a BP26 detention authority snapshot for a `custody:<id>` episode.
2. `custody_booking_identity_correction` — approve correction of the booking belief only where BP26 confirms the original BP03 person is unchanged and the booking snapshot exists.

The wildcard is restricted in the BP30 decision function to `scope_kind='custody'` and concrete `custody:<id>` references. It does not authorize investigation, other domains, release, transfer, or any other action. The BP26 runtime continues to require a completed BP25 arrest, canonical BP03 person linkage, the existing booking snapshot, and explicit BP26 authority/control records.

## Exact production operation

- Apply BP30 owner migration `0008_bp30_bp26_custody_authority_delegation.sql`.
- Advance the BP30 owner ledger from 7 to 8 only.
- Preserve global migration version 20, BP42 version 17 and BP39 version 2.
- Seed exactly two BP30 authority grants and two matching approved governance decisions.
- Do not create custody episodes, detainees, handover offers, person facts, or occupancy records.
- Do not alter BP26 facility/cell inventory, BP02 geography, BP25 arrests, or other blueprint ledgers.

## Guardrails

- Verify exact Neon project, production branch and database before applying.
- Read-only preflight must confirm BP30 version 7, global 20, BP42 17, BP39 2, BP26 contracts 2, one facility and four cells.
- Production database growth ceiling: **1 MiB**.
- Apply only the exact BP30 migration 0008 artifact; verify the two grants/decisions and wildcard restrictions after apply.
- The migration is idempotent and must fail on any conflicting pre-existing record.
- No Vercel or Render operation is authorized or required.

## Resulting policy references

- Detention: `BP30-DECISION-BP26-CUSTODY-DETENTION-V1`
- Booking correction: `BP30-DECISION-BP26-BOOKING-CORRECTION-V1`
- Actor: `npc-director:main`
- Grantor/proposer: `player:world-creator`

This is fictional game-world governance data only.


## Installation result — verified

- BP30 migration 0008 installed on the production Neon target.
- Applied in workflow run `52305183976`; corrected idempotent postflight passed in run `52305411612`.
- Read-only Neon verification: BP30 version 8; exactly two custody grants and two custody decisions; both approved actions resolve true for `npc-director:main`; release and non-custody scopes resolve false.
- Database size before: 158,089,216 bytes.
- Database size after: 158,097,408 bytes.
- Actual growth: 8,192 bytes.
- No custody episodes or custody records were seeded.
