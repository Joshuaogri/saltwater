# BP08 source collision and upstream interface matrix

Audit date: 2026-12-22  
Branch: `main`

This is a source-level reconciliation note. It does not authorize or perform a production migration.

## 1. Confirmed same-object collisions

| Object | Competing proposals | Reconciliation finding |
|---|---|---|
| `sw_police.roster_slot_npc_candidates_at_tick` | 0128, 0129, 0130, 0138, 0263 | Sequential return-shape/function evolution. 0129 explicitly says 0128's OUT shape must be dropped before expansion. 0263 explicitly requires dropping the earlier projection and recreates it using already-appointed unit members plus BP33 availability. Do not install all as independent migrations. Preserve only the final contract, with any required transition/drop logic captured in the canonical owner migration. |
| `sw_police.roster_slot_work_rest_readiness_at_tick` | 0133, 0135, 0264 | 0133 introduces full-shift work/rest evaluation; 0135 binds the roster plan to an exact BP33 policy version and replaces the evaluator; 0264 replaces it with the tick-zero opening-rest baseline. The final implementation must preserve non-opening full-shift semantics as well as the explicit opening baseline; this cannot be settled by choosing the highest filename without acceptance review. |
| `sw_police.roster_slot_eligibility_at_tick` | 0137, 0264 | 0137 introduces consolidated eligibility and historical leave-cancellation visibility; 0264 replaces the eligibility projection for opening baseline. Reconcile into one final reader retaining both leave semantics and opening tick-zero semantics. |
| `sw_police.unit_command_roles_at_tick` | 0123, 0258 | 0123 defines the substantive/acting command projection; 0258 integrates scoped opening-command delegation into that same projection. 0258 is an intentional extension, not an independent second function. |
| `sw_police.publish_duty_roster_plan_automatically` | 0151, 0265 | 0265 is the opening publication variant requiring three separately approved tick-zero delegation scopes. Reconcile as one writer without widening authority. |
| `sw_police.unit_temporary_attachment` and its event/lifecycle | 0154, 0242, 0245 | 0154 is an earlier attachment ledger/policy model; 0242 defines the canonical geographic responsibility and temporary attachment lifecycle and is referenced by 0241; 0245 adds BP37 duration enforcement. The schemas and lifecycle writers must be compared and consolidated. Do not apply both table definitions. |
| `sw_police.reconcile_deployments_for_incident_handover` | 0251, 0256 | 0251 establishes the BP12 handover accountability bridge; 0256 replaces/extends the function to include BP15 case-support deployments. Preserve BP12 handover authority and BP08 deployment ownership. |

Other proposals extend rather than duplicate objects, but still depend on specific upstream interfaces. These include 0241 deployment orders, 0243 unit dissolution controls, 0246 civilian classification, 0247 position qualification policy, and 0248 opening allocation ledger.

## 2. Upstream migration availability in current main

| Upstream owner | Current main evidence | BP08 impact |
|---|---|---|
| BP05 | 12 owner migrations installed in `db/domain-migrations/bp05/` | Organisational component, position and command ownership contracts are present in the migration chain. Validate exact signatures and grants against each BP08 call site. |
| BP06 | 10 owner migrations installed in `db/domain-migrations/bp06/` | Personnel, service, qualification-reference foundation and relevant grants exist. |
| BP07 | 5 owner migrations installed in `db/domain-migrations/bp07/` | Career episode, rank and post-appointment foundations exist, but production has zero post appointments; that is a data/activation blocker, not a missing SQL source file. |
| BP32 | Seven SQL files are archived in `db/domain-migrations/bp32/source-proposals/` (0145–0150 and 0255); there is no numbered BP32 owner migration chain. | BP08 0247 and roster qualification readers cannot assume qualification-definition, award, assessment or policy interfaces have been installed. BP32 proposals depend on BP30 governance and BP06 qualification-reference interfaces. |
| BP33 | Ten historical SQL proposals are now archived in `db/domain-migrations/bp33/source-proposals/` (0111, 0132, 0134, 0262, 0268, 0285–0289); there is still no numbered BP33 owner migration chain. `bp33-civilian-postgres.yml` is explicitly disabled and still references removed `db/proposals/0285–0291` files. | BP08 0129/0130/0133/0135/0136/0137/0263 and roster planning require BP33 employment availability, attendance, leave and work/rest policy relations. Source is now recovered, but schema installation and upstream dependency validation remain outstanding. |
| BP37 | 4 owner migrations installed in `db/domain-migrations/bp37/` | Temporal configuration and world-date readers exist; 0245 still needs a direct signature/permission compatibility check for `sw_runtime.get_active_temporal_configuration`. |
| BP42 | 4 owner migrations installed in `db/domain-migrations/bp42/` | Session/permission foundations exist for protected roster readers; verify the exact `matching_permission_grants` call contract and grants. |
| BP02 | 3 owner migrations installed | 0267 additionally needs the actual BP02 district read model and approved geography package contract. |

The presence of BP32 proposal files and BP33 runtime code is not evidence that their SQL relations exist. BP32 focused workflow runs Python compilation/tests only. BP33's PostgreSQL workflow is disabled (`if: false`) and is based on legacy migration/proposal paths.

## 3. Safe sequencing implications

1. Keep the 47 recovered BP08 files as an immutable historical source archive.
2. Define one canonical unit foundation and membership chain from 0026, 0048 and 0070; add 0119/0120 and the unit command/staffing readers only after exact BP05/BP06/BP07 contracts are checked.
3. Reconcile roster foundations and readers as one versioned chain, resolving the collision groups above. Do not apply the superseded intermediate readers as separate final objects.
4. Recover/reconcile and establish BP32 qualification SQL and BP33 HR SQL owner migration chains before applying BP08 qualification and roster integrations that depend on them.
5. Consolidate temporary attachment schema/lifecycle (0154 versus 0242) before deployment order 0241 and BP37 duration guard 0245.
6. Add the final unit lifecycle, civilian classification, position qualification and opening allocation structures only after their upstream interfaces are proven.
7. Create a fresh disposable PostgreSQL workflow that builds only from current owner migrations and runs the focused BP08 SQL acceptance tests. The old integrated workflow is not valid because its 226 legacy `db/proposals/` references are missing.
8. Keep all live opening-cohort allocation, 370 unit-post appointments, 20 reserve dispositions, 110 progression-pool dispositions and NPC roster publication outside the migration chain. They require separately reviewed runtime operations; the allocation source still says `production_import_authorized: false`.

## 4. Current status

- Historical BP08 proposal recovery: 47/47 byte-identical.
- Source collision inventory: identified; final consolidated SQL not yet authored.
- BP32 historical SQL source archive: 7/7 targeted qualification proposals present; upstream SQL owner chain absent.
- BP33 historical SQL source archive: 10/10 targeted HR proposals present; upstream SQL owner chain absent/legacy workflow disabled.
- Ordered BP08 owner migration chain: not yet authored.
- Disposable PostgreSQL validation against the current owner-migration layout: not yet run.
- Neon production: unchanged by this audit.

## 5. BP32/BP33 source recovery extension

To make the BP08 dependencies auditable, the following historical sources were also recovered into owner-scoped source archives:

- BP32: seven qualification/assessment proposals (0145–0150 and 0255). The chain must order the award-authority base (0145), qualification definitions/awards (0146), exact BP06 binding refinement (0147), award publication (0148), assessment outcome evidence (0149), assessment authority refinement (0150), and opening baseline evidence (0255) only after its exact prerequisites are proven.
- BP33: ten HR proposals (0111, 0132, 0134, 0262, 0268, 0285–0289). BP33 0111 supplies leave/attendance/availability readers but expects the `sw_hr.employment` and `sw_people.person` foundations to pre-exist. BP33 0132/0134 establish the versioned work/rest policy registry and controlled writer; 0262/0268 are opening baseline materialisers that require the canonical Chief appointment and active career-post records; 0285–0289 extend civilian assignment, employment, requisition, evidence and weekly-shift storage. The BP33 archive README records these as source only, not a production chain.
- Historical source verification compared Git blob hashes against parent commit `777ad61ff589f2f9b25702c05934d281531dba91`: BP08 47/47, targeted BP32 qualification 7/7, and BP33 HR 10/10 identical. The unrelated BP32 academy admission-age proposal and BP08 integration proposals were not moved into those owner archives.

### Additional BP33 base-schema gap

The recovered 0111 proposal starts by adding leave decisions, cancellation events, actual attendance and readers over `sw_hr.employment`; it does not create the employment register itself. The inspected BP04 0025 `sw_property.staff_role_link` table merely stores a unique `bp33_employment_ref` and must not be mistaken for the HR employment record. The current BP05 0001/0003/0004 and BP06 0001 owner migrations likewise do not create `sw_hr.employment`. A canonical BP33 employment foundation must be recovered or designed and validated before 0111, and therefore before BP08's BP33-dependent roster integration, can be considered installable.
