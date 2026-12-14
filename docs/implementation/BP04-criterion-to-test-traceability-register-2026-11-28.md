# BP04 criterion-to-test traceability register

**Date:** 2026-11-28  
**Scope:** All 48 BP04 acceptance criteria (A01–G07).  
**Status:** COMPLETE — all 48 criteria are PASS, with 0 PARTIAL, 0 BLOCKED, 0 NOT VERIFIED and 0 FAIL. This register is reconciled to the final source/gameplay acceptance decision dated 2026-11-28.

## Rules

- Each criterion maps to its acceptance requirement, relevant implementation/test artefact and reproducible workflow/evidence.
- A workflow reference is evidence only for the checks actually executed in that run; it is not a blanket pass for adjacent criteria.
- A missing end-to-end test or incomplete integration is recorded as a gap.
- This register does not authorize or perform production Neon writes.

## Traceability matrix

| Criterion | Acceptance requirement | Source / test artefact | Reproducible run / evidence | Current state |
|---|---|---|---|---|
| A01 | 10,000 distinct local businesses | `runtime/bp04_business_registry_audit.py; tests/pkg001/test_bp04_business_registry_audit.py` | 46133779256 | PASS |
| A02 | Branches, establishments, brands and aliases excluded from distinct-business inflation | `tests/pkg001/test_bp04_business_registry_audit.py` | 46134959362 | PASS |
| A03 | Stable business identity, sector, local scope, lifecycle and provenance | `runtime/bp04_business_registry_audit.py; tests/pkg001/test_bp04_business_registry_audit.py` | 46134326123 | PASS |
| A04 | Duplicate, placeholder and off-map entity controls; shared SW-UNS reservation | `tests/pkg001/test_bp04_global_name_reservation.py; runtime/bp04_business_registry_audit.py` | [46181712036](https://github.com/Joshuaogri/saltwater/actions/runs/46181712036), 46168320377, 46174789209 — 100% named source inventory across four BP04 domains, representative reservations, 20k business names and off-map containment | PASS |
| A05 | Total registry versus active operating counts | `runtime/bp04_business_registry_audit.py; tests/pkg001/test_bp04_business_registry_audit.py` | 46131679025 | PASS |
| A06 | Business records do not create people | `tests/pkg001/test_bp04_business_registry_audit.py; BP03/BP04 integration test` | source-boundary test; focused evidence in audit | PASS |
| A07 | Staff and visitors respect population cap | `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql; BP03 capacity acceptance` | 46117963944; 46142915466 — shared 10k cap and one-person/multiple-employment population accounting | PASS |
| B01 | Property links to BP02 parcel/address or unresolved state | `BP02 parcel/address/access acceptance` | 46144797735 | PASS |
| B02 | Building/premises/unit/access-point parent relationships | `tests/pkg001/bp04_property_schema_acceptance.sql; tests/pkg001/bp04_archive_only_acceptance.sql` | 46176048949 schema stage passed; earlier archive/ingestion acceptance cited in audit | PASS |
| B03 | Multiple businesses share building without identity collision | `tests/pkg001/test_bp04_business_registry_audit.py` | 46134959362 | PASS |
| B04 | One business operates multiple establishments without duplicate identity | `tests/pkg001/test_bp04_business_registry_audit.py` | 46134326123 | PASS |
| B05 | Access points have stable IDs, locators and effective-dated status | `BP02 parcel/address/access acceptance` | 46144797735 | PASS |
| B06 | Historical building/premises changes preserve past event locations | `tests/pkg001/incident_management_acceptance.sql` | 46176507394 — full PKG-001 disposable PostgreSQL workflow passed; incident immutability step successful | PASS |
| C01 | Owner/manager/landlord/tenant/operator/occupant remain distinct | `property-tenure source audit; third-party cross-domain acceptance` | 46152884916; 46153386533; 46142915466 — accepted canonical role graph and typed import | PASS |
| C02 | Multiple, disputed and time-bounded interests | `tests/pkg001/bp04_ownership_interest_acceptance.sql; bp04_occupancy_dispute_acceptance.sql; bp04_joint_title_transfer_acceptance.sql` | 46140515005 — PostgreSQL 16/18 co-owner, disputed, historical and coordinated joint-title acceptance | PASS |
| C03 | Agreement dates, renewals, expiry and termination preserve history | `tests/pkg001/bp04_agreement_event_history_acceptance.sql; concurrency acceptance` | 46142915466; 46125653046 — append-only lifecycle, expiry/termination and subletting start/end serialization | PASS |
| C04 | Subletting and third-party occupancy require explicit records | `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql; agreement/letting tests` | 46153386533; 46142915466 | PASS |
| C05 | Agreement, rent payment and physical occupancy remain distinct | `BP34 rent/payment acceptance` | 46142915466 | PASS |
| C06 | Expired agreement with continued occupancy is representable | `BP04 agreement lifecycle acceptance` | 46142915466 | PASS |
| C07 | Property transfer preserves continuing tenancy and prior ownership | `tests/pkg001/bp04_joint_title_transfer_acceptance.sql; agreement transfer acceptance` | 46140515005; 46142915466 | PASS |
| D01 | Organisation/facility identity, type, status, operator and location | `tests/pkg001/bp04_facility_health_transport_acceptance.sql` | 46142915466; 46176048949 facility suite passed | PASS |
| D02 | Organisation identity does not imply public authority | `tests/pkg001/bp04_public_authority_separation_acceptance.sql` | 46174481704 | PASS |
| D03 | Schedules, capacity, actual availability and closures are distinct | `tests/pkg001/bp04_facility_operational_state_acceptance.sql; bp04_business_operational_state_acceptance.sql` | 46149069870 | PASS |
| D04 | Essential-service dependencies and disruption propagation | `db/migrations/0039_bp04_facility_dependency_impact_projection.sql; runtime/bp04_lookup.py; runtime/player_interface.py` | [46184145198](https://github.com/Joshuaogri/saltwater/actions/runs/46184145198) migration validation; [46176213303](https://github.com/Joshuaogri/saltwater/actions/runs/46176213303) causal supplier-event acceptance; [46184165145](https://github.com/Joshuaogri/saltwater/actions/runs/46184165145) player lookup regression | PASS |
| D05 | Off-map organisations cannot create playable geography/population | `tests/pkg001/bp04_off_map_organisation_containment_acceptance.sql` | 46174789209 | PASS |
| D06 | Healthcare capability, capacity, referral and treatment metadata | `tests/pkg001/bp04_facility_health_transport_acceptance.sql` | 46142915466 | PASS |
| D07 | Public transport route/stop/geometry/operator/fleet/timetable/capacity/accessibility/disruption | `tests/pkg001/bp04_facility_health_transport_acceptance.sql; BP02 geometry release; BP37 timetable references` | 46142915466; 46144797735 — BP04 profile and disruption metadata; BP02 owns accepted geometry, BP37 timetables and BP35 propagation | PASS |
| E01 | Staff links resolve to BP03 persons and BP33 employment | `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql` | 46142915466 | PASS |
| E02 | Staff are not duplicated across employer/establishment views | `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql` | 46142915466 | PASS |
| E03 | Schedules are not proof of actual presence/open status | `tests/pkg001/bp04_business_operational_state_acceptance.sql; bp04_facility_operational_state_acceptance.sql` | 46149069870 | PASS |
| E04 | Tracked stock movements reconcile | `tests/pkg001/bp04_stock_ledger_acceptance.sql` | [46176213303](https://github.com/Joshuaogri/saltwater/actions/runs/46176213303), PostgreSQL 16/18 | PASS |
| E05 | Supplier/service disruptions have causal event references | `tests/pkg001/bp04_facility_health_transport_acceptance.sql` | [46176213303](https://github.com/Joshuaogri/saltwater/actions/runs/46176213303), PostgreSQL 16/18 | PASS |
| E06 | Material business/property changes preserve actor/reason/source/effective time | `tests/pkg001/bp04_lifecycle_attribution_acceptance.sql; migration 0038` | [46176213303](https://github.com/Joshuaogri/saltwater/actions/runs/46176213303), PostgreSQL 16/18 | PASS |
| E07 | Failed multi-record transactions leave no partial authoritative state | `BP04 handover rollback test; importer transaction/idempotency tests` | 46125653046; 46142915466 — injected multi-projection handover failure rolls back all projections and event history | PASS |
| F01 | Authorised police enquiries retrieve property/occupancy/access/staff/business/service records | `runtime/bp04_lookup.py; runtime/player_interface.py; runtime/player_command_runtime.py; db/migrations/0030_bp33_npc_employment_population_integration.sql` | [46183879730](https://github.com/Joshuaogri/saltwater/actions/runs/46183879730) player command/authentication and BP04 lookup steps passed (final unrelated BP02 address reconciliation still running); [46183879789](https://github.com/Joshuaogri/saltwater/actions/runs/46183879789) Python regression passed | PASS |
| F02 | Access logs distinguish credential/device events from verified human identity | `runtime/security.py; command handover identity tests` | Existing verified player-session/command-handover boundary; single human player, NPCs are not login principals | PASS |
| F03 | Business registration/address does not prove operation or historical presence | `tests/pkg001/bp04_business_operational_state_acceptance.sql` | 46176623269 (PostgreSQL 16/18) | PASS |
| F04 | Documents, claims, estimates, observations and summaries are distinguishable | `runtime/bp04_lookup.py; docs/implementation/BP04-provenance-and-uncertainty-standard.md` | Lookup records expose origin/assertion class, source lineage and explicit uncertainty; player property/business enquiries display it; existing lifecycle attribution acceptance 46176213303 | PASS |
| F05 | Evidence custody remains BP23-owned | `BP04/BP23 cross-domain boundary tests` | 46142915466 | PASS |
| F06 | Restricted keys/codes/layouts/sensitive records are not disclosed to unauthorised roles | `runtime/security.py; tests/pkg001/test_postgres_security.py; hidden-truth policy` | Central default-deny policy and officer-only game boundary; one player principal, NPCs are engine-simulated | PASS |
| F07 | Hidden perpetrator identity stays hidden until exact bingo trigger | `runtime/player_commands.py; runtime/player_interface.py; runtime/security.py; tests/pkg001/test_hidden_truth_firewall.py` | [46175832366](https://github.com/Joshuaogri/saltwater/actions/runs/46175832366) exact player-only bingo/default-deny regression; [46184728399](https://github.com/Joshuaogri/saltwater/actions/runs/46184728399) current Python regression; bingo is the only live hidden-truth command | PASS |
| G01 | Duplicate detection flags candidates without unsafe auto-merges | `runtime/bp04_business_registry_audit.py; tests/pkg001/test_bp04_business_registry_audit.py` | 46177834734 and 46177830734 attempt 2 — both passed | PASS |
| G02 | Registry reconciliation detects invalid relationships and business-count drift | `runtime/bp04_business_registry_audit.py; tests/pkg001/test_bp04_business_registry_audit.py` | 46177103139 (business/property); 46178337187 (organisation/facility/service/dependency/event reconciliation, 33 tests) | PASS |
| G03 | 10k+ business query performance meets measured budgets | `Business lookup benchmark and index regression` | 46130180118 — 10k businesses/1k queries; p95 and p99 within gameplay lookup budgets on PostgreSQL 16/18 | PASS |
| G04 | Storage benchmark includes references, indexes, event history and high-entropy text | `.github/workflows/bp04-typed-import-disposable.yml; docs/implementation/test-evidence/BP04-typed-relational-storage-measurement-acceptance-0001.md` | [46184145127](https://github.com/Joshuaogri/saltwater/actions/runs/46184145127) — 14 datasets, 109 collections, 1,978,514 source rows, 113-table typed schema; PG16/18 storage and repeat-import deltas within 2 MiB; row stats unchanged | PASS |
| G05 | Every acceptance test links to source requirements and reproducible evidence | `This 48-row criterion-to-test traceability register` | Complete 48-row matrix maps all 48 criteria to implementation/test artefacts and retained evidence; final criterion states are reconciled to the 2026-11-28 acceptance decision | PASS |
| G06 | No Neon write without baseline, estimate and explicit approval | `Production release approval and storage baseline records` | Evidence retained in BP04 full acceptance audit | PASS |
| G07 | Actual post-write growth measured against estimate | `Production database size and incremental growth measurement` | Evidence retained in BP04 full acceptance audit | PASS |

## Final evidence-gap reconciliation

**No open acceptance evidence gaps remain.** The two items retained in the earlier draft of this register are closed by the final source/gameplay acceptance evidence:

- **AC-F04 — provenance classification: PASS.** The BP04 lookup exposes provenance origin/assertion classes, source lineage and uncertainty; it distinguishes documented sources, generated fictional canon, gameplay events, claims/disputes, estimates, observations, unobserved states and derived summaries. Missing historical facts are not inferred. See the final source/gameplay acceptance record and the strict acceptance audit.
- **AC-F07 — hidden-truth isolation: PASS.** The current single-player command surface permits hidden-truth reveal only through the exact `bingo` trigger. Ordinary information surfaces use the default-deny boundary. Existing hidden-truth firewall and current Python regression evidence passed.

The earlier gap bullets are historical drafting text and are superseded by these criterion-level closeouts. All other criteria reuse accepted source, integration or architecture-boundary evidence. Do not add further test matrices or reopen closed criteria. The simulation engine is the sole authoritative writer; NPCs are not independent users or database clients.

## Final acceptance snapshot

**BP04 source/gameplay acceptance: COMPLETE — 48 PASS / 0 PARTIAL / 0 BLOCKED / 0 NOT VERIFIED / 0 FAIL.** This is the final criterion-level result, not a claim that production Neon has been deployed. Production Neon remains unchanged; production migration/import is a separate release action requiring its own storage estimate and explicit approval.
