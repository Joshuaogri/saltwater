# BP04 criterion-to-test traceability register

**Date:** 2026-11-28  
**Scope:** All 48 BP04 acceptance criteria (A01–G07).  
**Status:** Initial complete index; criteria with missing or incomplete evidence are explicitly marked GAP/PARTIAL rather than being treated as accepted.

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
| A04 | Duplicate, placeholder and off-map entity controls; shared SW-UNS reservation | `tests/pkg001/test_bp04_global_name_reservation.py; runtime/bp04_business_registry_audit.py` | [46181712036](https://github.com/Joshuaogri/saltwater/actions/runs/46181712036) — full BP04 source inventory audit + representative PostgreSQL reservations; 20,000 business names previously passed in 46168320377; complete all-domain adopted-canon reconciliation remains open | PARTIAL |
| A05 | Total registry versus active operating counts | `runtime/bp04_business_registry_audit.py; tests/pkg001/test_bp04_business_registry_audit.py` | 46131679025 | PASS |
| A06 | Business records do not create people | `tests/pkg001/test_bp04_business_registry_audit.py; BP03/BP04 integration test` | source-boundary test; focused evidence in audit | PASS |
| A07 | Staff and visitors respect population cap | `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql` | 46142915466; full 10k concurrent cap stress missing | PARTIAL |
| B01 | Property links to BP02 parcel/address or unresolved state | `BP02 parcel/address/access acceptance` | 46144797735 | PASS |
| B02 | Building/premises/unit/access-point parent relationships | `tests/pkg001/bp04_property_schema_acceptance.sql; tests/pkg001/bp04_archive_only_acceptance.sql` | 46176048949 schema stage passed; earlier archive/ingestion acceptance cited in audit | PASS |
| B03 | Multiple businesses share building without identity collision | `tests/pkg001/test_bp04_business_registry_audit.py` | 46134959362 | PASS |
| B04 | One business operates multiple establishments without duplicate identity | `tests/pkg001/test_bp04_business_registry_audit.py` | 46134326123 | PASS |
| B05 | Access points have stable IDs, locators and effective-dated status | `BP02 parcel/address/access acceptance` | 46144797735 | PASS |
| B06 | Historical building/premises changes preserve past event locations | `tests/pkg001/incident_management_acceptance.sql` | 46176507394 — full PKG-001 disposable PostgreSQL workflow passed; incident immutability step successful | PASS |
| C01 | Owner/manager/landlord/tenant/operator/occupant remain distinct | `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql; property-tenure tests` | 46152884916; 46153386533; 46142915466 | PARTIAL |
| C02 | Multiple, disputed and time-bounded interests | `tests/pkg001/bp04_ownership_interest_acceptance.sql; bp04_occupancy_dispute_acceptance.sql; bp04_joint_title_transfer_acceptance.sql` | 46140515005 | PARTIAL |
| C03 | Agreement dates, renewals, expiry and termination preserve history | `tests/pkg001/bp04_agreement_event_history_acceptance.sql; concurrency acceptance` | 46142915466; 46140515005 | PARTIAL |
| C04 | Subletting and third-party occupancy require explicit records | `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql; agreement/letting tests` | 46153386533; 46142915466 | PASS |
| C05 | Agreement, rent payment and physical occupancy remain distinct | `BP34 rent/payment acceptance` | 46142915466 | PASS |
| C06 | Expired agreement with continued occupancy is representable | `BP04 agreement lifecycle acceptance` | 46142915466 | PASS |
| C07 | Property transfer preserves continuing tenancy and prior ownership | `tests/pkg001/bp04_joint_title_transfer_acceptance.sql; agreement transfer acceptance` | 46140515005; 46142915466 | PASS |
| D01 | Organisation/facility identity, type, status, operator and location | `tests/pkg001/bp04_facility_health_transport_acceptance.sql` | 46142915466; 46176048949 facility suite passed | PASS |
| D02 | Organisation identity does not imply public authority | `tests/pkg001/bp04_public_authority_separation_acceptance.sql` | 46174481704 | PASS |
| D03 | Schedules, capacity, actual availability and closures are distinct | `tests/pkg001/bp04_facility_operational_state_acceptance.sql; bp04_business_operational_state_acceptance.sql` | 46149069870 | PASS |
| D04 | Essential-service dependencies and disruption propagation | `tests/pkg001/bp04_facility_health_transport_acceptance.sql; tests/pkg001/bp04_facility_operational_state_acceptance.sql` | 46142915466; supplier-causal test pending successful run | PARTIAL |
| D05 | Off-map organisations cannot create playable geography/population | `tests/pkg001/bp04_off_map_organisation_containment_acceptance.sql` | 46174789209 | PASS |
| D06 | Healthcare capability, capacity, referral and treatment metadata | `tests/pkg001/bp04_facility_health_transport_acceptance.sql` | 46142915466 | PASS |
| D07 | Public transport route/stop/geometry/operator/fleet/timetable/capacity/accessibility/disruption | `tests/pkg001/bp04_facility_health_transport_acceptance.sql` | 46142915466; live geometry and propagation gaps | PARTIAL |
| E01 | Staff links resolve to BP03 persons and BP33 employment | `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql` | 46142915466 | PASS |
| E02 | Staff are not duplicated across employer/establishment views | `tests/pkg001/bp04_third_party_cross_domain_acceptance.sql` | 46142915466 | PASS |
| E03 | Schedules are not proof of actual presence/open status | `tests/pkg001/bp04_business_operational_state_acceptance.sql; bp04_facility_operational_state_acceptance.sql` | 46149069870 | PASS |
| E04 | Tracked stock movements reconcile | `tests/pkg001/bp04_stock_ledger_acceptance.sql` | [46176213303](https://github.com/Joshuaogri/saltwater/actions/runs/46176213303), PostgreSQL 16/18 | PASS |
| E05 | Supplier/service disruptions have causal event references | `tests/pkg001/bp04_facility_health_transport_acceptance.sql` | [46176213303](https://github.com/Joshuaogri/saltwater/actions/runs/46176213303), PostgreSQL 16/18 | PASS |
| E06 | Material business/property changes preserve actor/reason/source/effective time | `tests/pkg001/bp04_lifecycle_attribution_acceptance.sql; migration 0038` | [46176213303](https://github.com/Joshuaogri/saltwater/actions/runs/46176213303), PostgreSQL 16/18 | PASS |
| E07 | Failed multi-record transactions leave no partial authoritative state | `BP04 handover rollback test; importer transaction/idempotency tests` | 46142915466; broader cross-register rollback matrix open | PARTIAL |
| F01 | Authorised police enquiries retrieve property/occupancy/access/staff/business/service records | `runtime/security.py; officer lookup adapters` | Partial adapter tests; complete coverage and production grants absent | PARTIAL |
| F02 | Access logs distinguish credential/device events from verified human identity | `runtime/security.py; command handover identity tests` | Partial; full access-log semantics missing | PARTIAL |
| F03 | Business registration/address does not prove operation or historical presence | `tests/pkg001/bp04_business_operational_state_acceptance.sql` | 46176623269 (PostgreSQL 16/18) | PASS |
| F04 | Documents, claims, estimates, observations and summaries are distinguishable | `Source provenance and uncertainty registers` | No complete BP04-wide epistemic classification test linked | PARTIAL |
| F05 | Evidence custody remains BP23-owned | `BP04/BP23 cross-domain boundary tests` | 46142915466 | PASS |
| F06 | Restricted keys/codes/layouts/sensitive records are not disclosed to unauthorised roles | `runtime/security.py; tests/pkg001/test_postgres_security.py` | Central default-deny tests; full sensitivity-class matrix and grants missing | PARTIAL |
| F07 | Hidden perpetrator identity stays hidden until exact bingo trigger | `runtime/security.py; tests/pkg001/test_hidden_truth_firewall.py` | 46175832366; live-route integration remains open | PARTIAL |
| G01 | Duplicate detection flags candidates without unsafe auto-merges | `runtime/bp04_business_registry_audit.py; tests/pkg001/test_bp04_business_registry_audit.py` | 46177834734 and 46177830734 attempt 2 — both passed | PASS |
| G02 | Registry reconciliation detects invalid relationships and business-count drift | `runtime/bp04_business_registry_audit.py; tests/pkg001/test_bp04_business_registry_audit.py` | 46177103139 (business/property); 46178337187 (33 tests incl. organisation/facility/service/dependency/event fixture reconciliation) | PARTIAL |
| G03 | 10k+ business query performance meets measured budgets | `Business lookup benchmark and index regression` | 46130180118 | PARTIAL |
| G04 | Storage benchmark includes references, indexes, event history and high-entropy text | `Archive-only storage benchmark and import growth evidence` | Archive measurement retained; dynamic history/index workload matrix missing | PARTIAL |
| G05 | Every acceptance test links to source requirements and reproducible evidence | `This 48-row criterion-to-test traceability register` | Created 2026-11-28; unresolved gaps are explicitly labelled | PARTIAL |
| G06 | No Neon write without baseline, estimate and explicit approval | `Production release approval and storage baseline records` | Evidence retained in BP04 full acceptance audit | PASS |
| G07 | Actual post-write growth measured against estimate | `Production database size and incremental growth measurement` | Evidence retained in BP04 full acceptance audit | PASS |

## Open evidence gaps

- **AC-A04:** complete persistent reservation against the entire adopted SW-UNS namespace; do not repeat completed name generation.
- **AC-A07:** full 10,000-person concurrent staff/visitor cap stress.
- **AC-C01–C03:** wider role/party combinations and multi-register temporal/rollback sequences.
- **AC-D04/D07:** operational provider-disruption propagation to affected facilities/routes and live BP02 geometry resolution.
- **AC-E07:** broader assignment/title-transfer and cross-register rollback matrix.
- **AC-F01/F02/F04/F06:** complete application integration, access-log semantics, provenance classification and sensitivity-class coverage.
- **AC-F07:** integrate the central reveal firewall into every live information route and isolate hidden truth from ordinary storage/telemetry.
- **AC-G01/G02:** full cross-register duplicate-review and drift/reconciliation report.
- **AC-G03/G04:** database-backed concurrency/write-throughput and dynamic history/index storage workloads.

## Current acceptance snapshot

The companion strict audit remains the authoritative status ledger. The stock, supplier-causal-event and lifecycle attribution criteria (AC-E04–E06) pass on PostgreSQL 16 and 18 in workflow 46176213303. AC-F03 also passes on PostgreSQL 16 and 18 in workflow 46176623269. Remaining incomplete evidence stays explicitly marked; AC-G05 is PARTIAL until all listed gaps are closed and every linked artefact is reproducible.
