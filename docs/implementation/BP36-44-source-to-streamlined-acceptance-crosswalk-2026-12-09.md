# BP36–BP44 source-to-streamlined acceptance crosswalk

**Date:** 2026-12-09  
**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main`  
**Formal authority:** `docs/blueprint/BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md`  
**Purpose:** Reconcile every BP36–BP44 formal criterion to the actual division source and identify existing implementation/test evidence without treating a source statement, test file, or bounded pass as division-wide completion.

## 1. Rules and result

- The consolidated catalogue is the formal sign-off denominator. BP36–BP44 contain 105 criteria: BP36 9, BP37 12, BP38 14, BP39 12, BP40 10, BP41 10, BP42 14, BP43 12, BP44 12.
- The original detailed specifications remain authoritative source material for domain meaning. This crosswalk does not delete requirements or invent legacy AT identifiers.
- Where a specification has stable source requirement IDs, retain them in that specification. Where it has prose-only requirements, the source anchor below is a named section/topic, not a fabricated ID.
- Existing tests are implementation evidence candidates. A mapped test file or method is not a pass unless a current workflow run for the exact commit reports success.
- A passing focused test establishes only its asserted behaviour. It does not establish deferred integrations, production persistence, full security coverage, full restore, or division-wide verification.
- No Neon production write, migration, import, backup, restore, or upload is performed by this documentation change.

## 2. BP36 — Relationships and social context (9)

**Source:** `docs/blueprint/divisions/BP-36-RELATIONSHIPS-AND-SOCIAL-CONTEXT.md`  
**Implementation asset:** `runtime/bp36_social_context.py`  
**Focused tests:** `tests/pkg001/test_bp36_social_context.py` (18 tests)

| Formal criterion | Source requirement anchor | Existing evidence / gap |
|---|---|---|
| BP36-AT-01 Canonical entities | “What BP36 owns/does not own”; Simple rules 1 and 6–7 | Runtime uses BP03 person references and household records. BP04 organisation/property endpoint integration is not evidenced by this compact file. |
| BP36-AT-02 Relationship semantics | Simple rules 3–4; relationship assertion/type lifecycle | Tests cover sourced, initially unverified relationships and explicit verification. The PostgreSQL writer now adds BP42-gated VERIFIED activation and DISPUTED transitions through immutable successor versions; taxonomy breadth is not demonstrated. The expanded transition acceptance passed in PKG-001 run `48344527956` on commit `5ea5d19d8f043e6e5e17f0117deb07510759ebba`; isolated writer boundary, durable BP42 adapter contract and real PostgreSQL lifecycle steps all succeeded. Taxonomy breadth is not demonstrated. |
| BP36-AT-03 Effective chronology | Simple rules 2 and 5; source, actor, tick and immutable history | Tests cover immutable history and append-only event history. Relationship verification/dispute now appends effective-tick successor versions without rewriting prior assertions; full effective-date querying/reconstruction remains unproven. |
| BP36-AT-04 Multiple perspectives | Simple rules 3–5; dispute and correction | Unit tests cover dispute preserving prior assertion; the new PostgreSQL lifecycle test asserts the ASSERTED → VERIFIED ACTIVE → DISPUTED version chain and exact transition replay. One-sided/conflicting perspective breadth needs additional acceptance. |
| BP36-AT-05 No guilt inference | Simple rule 8 | This is an explicit source invariant; no dedicated adversarial guilt-inference test is identified in the focused eight-test file. |
| BP36-AT-06 Case relevance | “What BP36 does not own”; BP15/BP16 ownership boundary | No case-relevance owner adapter is listed in the compact implementation. |
| BP36-AT-07 Privacy | Confidential visibility labels; BP42 permission enforcement | Protected PostgreSQL reads/writes require BP42 decisions. Optional player composition now uses `create_bp36_postgres_authorizer` over `PostgresSessionVerifier`, `PostgresGrantProvider` and `PostgresAuditSink`; canonical `player:<principal-uuid>` is bound to the verified session, and each decision is durably audited. The trusted host must inject its credential resolver; NPC Director operations now have an optional separate BP42 `service` principal resolver; NPCs themselves do not receive sessions or credentials. The expanded disposable PostgreSQL integration passed in PKG-001 run `48344527956` on commit `5ea5d19d8f043e6e5e17f0117deb07510759ebba`, including the real BP42-backed player and NPC Director service-principal paths. Search, aggregation and generated-dialogue enforcement remain unimplemented. Search, aggregation and generated-dialogue enforcement remain unimplemented. |
| BP36-AT-08 NPC knowledge | Simple rules 8 and 10; cross-domain NPC knowledge projection | `PostgresBP03PersonKnowledgeReader` reuses the existing BP03 per-person ledger, requires the actual BP42 policy adapter before opening the DB connection, scopes to one canonical person, and excludes knowledge acquired/recorded after the requested tick. It returns source/confidence metadata only. NPC Director task/dialogue consumption, source-content visibility, inferred-knowledge controls and broader cross-domain projection remain unimplemented. No pass claim. |
| BP36-AT-09 Persistence and evidence | BP38/BP39 ownership and restore validation | BP36 now supplies an explicit read-only BP39 domain restore validator for the existing BP03 knowledge ledger; the BP39 coordinator preserves separate owner gates and fails closed. Relationship assertions and state transitions now have a disposable-PostgreSQL writer path with immutable state-version rows and append-only events. The baseline real PostgreSQL lifecycle passed in PKG-001 run `48342438872`; the expanded transition and restore-validator lifecycle passed in PKG-001 run `48350492200` on commit `f633fe498ccfc2d18d72914d7a5a6c6be1a03fb2`. BP39 relationship/household checkpoint restore validation is now implemented as a read-only BP36 owner gate. The callback resolves the exact checkpoint tick from `sw_runtime.checkpoint_manifest`, then validates the isolated restore target; it is supplied explicitly to `PostgresRecoveryStore.validate_checkpoint_with_domains()` and is not silently registered for every restore. Its unit tests and the full disposable PostgreSQL BP36 proposal/writer/BP42/lifecycle sequence passed on commit `f633fe498ccfc2d18d72914d7a5a6c6be1a03fb2` in PKG-001 run `48350492200`. No claim of complete BP36 durability or automatic all-domain registration. |

**Test inventory:** the BP36 test assets include eighteen focused social-context tests, seventeen isolated fake-connection writer tests, five durable BP42 adapter contract tests, and one disposable PostgreSQL lifecycle integration test. The integration test seeds disposable BP42 player and Director-service principal/session/policy/grant records and exercises the durable session verifier, decision-scoped grant reader and audit sink for both actor classes. The BP36 integration test passed (`Ran 1 test ... OK`) in PKG-001 run `48342438872` on commit `606e7aeb`; fast-feedback run `48342439261` also passed. The additional relationship successor-version test and complete disposable PostgreSQL lifecycle passed in PKG-001 run `48344527956` on commit `5ea5d19d8f043e6e5e17f0117deb07510759ebba`; the four BP36-specific steps all succeeded. These suites do not cover all nine formal criteria end-to-end.

## 3. BP37 — Time and scheduling (12)

**Source:** `docs/blueprint/divisions/BP-37-TIME-AND-SCHEDULING.md`  
**Runtime:** `runtime/temporal.py`, `runtime/scheduling.py`  
**Tests:** `tests/pkg001/test_temporal.py`, `tests/pkg001/test_scheduling.py`, `tests/pkg001/test_temporal_postgres.py`, `tests/pkg001/scheduling_acceptance.sql`, `tests/pkg001/temporal_configuration_acceptance.sql`

| Formal criterion | Source requirement anchor | Existing evidence / gap |
|---|---|---|
| BP37-AT-01 Single authoritative clock | §§1–3 Purpose, scope and binding canon; canonical tick clock | Runtime clock and temporal projection exist; tests cover authoritative tick and configuration versions. Full all-domain adoption is not established. |
| BP37-AT-02 Explicit advancement | §1 no device-time progression; scheduler due-tick semantics | Scheduling tests confirm work waits for due tick and repeating schedules derive from simulation ticks. Full player-command boundary across all domains remains broader. |
| BP37-AT-03 Pause/resume | §1 pause/absence freeze; pause watermark rules | Tests cover paused, absent, recovering, safe-halt and stopped freeze. Exact full-world cross-domain freeze still requires integration evidence. |
| BP37-AT-04 Calendar correctness | Scope: calendar/timezone/civil-time rules | Temporal tests cover configured calendars, offsets, ambiguous/nonexistent local times and exact transition ticks. Full division acceptance is not claimed. |
| BP37-AT-05 Schedule ownership | Schedule/occurrence lifecycle and owner-handler delegation | Tests cover handler registration, ownership and required owner handler. Domain-specific schedule adoption is partial. |
| BP37-AT-06 Recurrence and exceptions | Recurrence, expiry, cancellation and occurrence history | Tests cover repeating schedule, expiry and due-tick behaviour. Full exception/skip/reschedule history breadth remains incomplete. |
| BP37-AT-07 Event ordering | Deterministic ordering and causal prerequisites | Tests cover deterministic due priority/ID ordering. Cross-domain causal prerequisite coverage remains to be reconciled. |
| BP37-AT-08 Execution handoff | Domain owner validates/commits; BP35 coordinates | Tests cover owner handler requirement, retryable failure and no false completion. Full owner-handler matrix is not established. |
| BP37-AT-09 Deadlines and availability | Domain schedules and simulation-time-only availability | Existing scheduler/temporal foundations support this contract; full police, court, custody, business and service availability reconciliation is not evidenced by the focused tests alone. |
| BP37-AT-10 Concurrency and idempotency | Serialized advancement, claims, retries and queue rebuild | Tests cover concurrent claims and registration idempotency/conflict. Full concurrent clock-advance and multi-worker replay acceptance remains broader. |
| BP37-AT-11 Chronology and correction | Effective/recorded/occurred time and additive correction | Temporal engine provides canonical time; the complete cross-domain chronology/correction contract is not proven by the listed focused tests. |
| BP37-AT-12 Persistence and evidence | Recovery, checkpoint, replay and evidence requirements | Prior disposable PostgreSQL workflow is cited in source for bounded temporal configuration/checkpoint work. No production Neon write; complete queue/checkpoint recovery matrix remains outstanding. |

**Status clarification:** BP37 is **COMPLETE for the compact single-player gameplay baseline**, as recorded in the source specification and completion register. The 12-criterion expanded/division-wide sign-off remains PARTIAL: advanced exception administration, complete occurrence history, full domain-owner adoption and expanded recovery/concurrency coverage remain deferred. The compact completion does not claim those wider criteria have passed.

## 4. BP38 — Records and databases (14)

**Source:** `docs/blueprint/divisions/BP-38-RECORDS-AND-DATABASES.md`  
**Runtime:** `runtime/bp38_record_store.py`; existing controlled naming adapter `runtime/postgres_naming.py`  
**Tests:** `tests/pkg001/test_bp38_record_store.py` and existing disposable PostgreSQL/naming acceptance assets.

| Formal criterion | Source requirement anchor | Existing evidence / gap |
|---|---|---|
| BP38-AT-01 Single ownership | §1 canonical data architecture; domain ownership exclusions | `sw_core.blueprint_owner_registry` contains 44 unique blueprint codes and owner namespaces; each record schema contract names one owning blueprint. Verified in disposable PostgreSQL run `48574977212`. |
| BP38-AT-02 Referential integrity | Scope: keys, constraints, typed references and relationships | The database registry maps all 44 blueprint namespaces plus BP03 `person` and BP15 `case` aliases; unknown namespaces and unresolved BP19 references are rejected. External references remain explicitly unresolved under their owner contract. Verified in run `48574977212`; domain-owned target lifecycle remains with the domain. |
| BP38-AT-03 Schema contracts | Scope: schemas, data dictionaries, versioning and compatibility | Versioned schema contracts enforce owning blueprint, required fields (including domain-specific alternative state fields), sensitivity label and 64 KiB payload ceiling at the PostgreSQL insert boundary. Unknown types and missing fields are rejected; verified in run `48574977212`. Domain-specific schemas remain owned by their divisions. |
| BP38-AT-04 Lifecycle constraints | Scope: lifecycle/state integrity and data-boundary enforcement | Canonical records, record events, owner registry and schema/reference contracts are database-enforced append-only; corrections create linked successor versions. Domain-specific transitions remain with their owning services. Verified in run `48574977212`. |
| BP38-AT-05 Population and business invariants | Scope/exclusions: BP03 and BP04 canonical ownership; single-city population/business canon | BP38 now declares all 44 owner namespaces and leaves person/business identity and lifecycle with BP03/BP04. Full disposable PKG-001 acceptance passed the population, business identity and owner-integration gates in run `48575197723`. |
| BP38-AT-06 Provenance and source integrity | Scope: immutable source history, provenance and derived records | Durable records retain source reference, actor, simulation tick, canonical content digest and immutable event reason; corrections preserve prior versions. Verified by create/correction and append-only tests in run `48574977212`. Domain source/derivative meaning remains with source owners. |
| BP38-AT-07 Versioning and correction | Scope: versioning and correction lineage | PostgreSQL correction creates one linked successor, preserves the original, rejects conflicting replay and enforces monotonic ticks. Verified in run `48574977212`. |
| BP38-AT-08 Atomic transactions | Scope: transaction boundaries and atomicity | Failure injection forces the audit-event insert to fail after record insertion and proves the record insert rolls back. The fixture is isolated from BP18's owner-specific record-history invariant. Verified in run `48574977212`. |
| BP38-AT-09 Concurrency and idempotency | Scope: constraints, idempotency and concurrency | Disposable PostgreSQL tests prove concurrent create replay yields one record/event and concurrent correction replay yields one successor; conflicting keys are rejected. Verified in run `48574977212`. Broader domain invariant races remain with BP03/BP04 owner tests. |
| BP38-AT-10 Event and outbox consistency | Scope: event/source record storage and transaction boundaries | `canonical_record_outbox` exposes immutable events joined to their committed source records; record and event writes share one transaction. Rollback and outbox consistency tests passed in run `48574977212`. No external delivery queue is claimed for this single-player baseline. |
| BP38-AT-11 Search and read models | Scope: query/search/pagination/export and rebuildable projections | `canonical_record_current` is a rebuildable latest-version view; existing adapter supports stable ordered listing, history and typed-reference lookup. The base append-only trigger prevents a read projection from mutating owner records. Verified in run `48574977212`. |
| BP38-AT-12 Security and privacy | Scope: data-layer access interfaces and safe diagnostics | Schema contracts carry sensitivity labels; public access is revoked and existing game roles receive read-only access to the contract/read views when present. BP42 access and hidden-truth checkpoint/restore gates passed in the full PKG-001 run `48575197723`. |
| BP38-AT-13 Environment and migration control | Scope and write restriction: GitHub, disposable PostgreSQL and production Neon separation | Migration `0101` is versioned in GitHub and applied only in isolated PostgreSQL workflows; no Neon connection, schema, migration, seed, import or upload was performed. Verified in run `48574977212`. |
| BP38-AT-14 Integrity and evidence | Scope: reconciliation, storage and schema-level test evidence | `canonical_record_integrity` reports unregistered schemas/namespaces, orphan events and broken successor links. Nineteen focused PostgreSQL tests and the full BP03/BP04/BP18/BP36/BP39/BP42 disposable integration workflow passed in runs `48574977212` and `48575197723`. |

**Test inventory:** 19 disposable-PostgreSQL tests cover canonical create/correction, idempotency and concurrency, rollback atomicity, 44-blueprint ownership, schema enforcement, typed reference ownership/resolution, immutable records/events/contracts, outbox/current views, integrity reconciliation and BP19 persistence. The full PKG-001 cross-domain gate passed in run `48575197723`; the compact BP38 baseline is VERIFIED.

## 5. BP39 — Persistence and recovery (12)

**Source:** `docs/blueprint/divisions/BP-39-PERSISTENCE-AND-RECOVERY.md`  
**Assets:** `tests/pkg001/bp39_recovery_acceptance.sql`, `tests/pkg001/bp06_bp39_personnel_restore_acceptance.sql`, and the existing checkpoint/recovery adapters referenced by BP37/BP39 source.

| Formal criterion | Source requirement anchor | Existing evidence / gap |
|---|---|---|
| BP39-AT-01 Approved recovery policy | §2 backup policy, retention, RPO/RTO and owners | Source defines required policy; no approved operational backup policy is evidenced here. |
| BP39-AT-02 Complete backup coverage | §2 coverage and reconstruction path | Coverage requirement is specified; no executed complete production backup manifest is shown. |
| BP39-AT-03 Consistent checkpoints | §2 consistent checkpoints/manifests; BP37 watermark | Bounded checkpoint/recovery integration is referenced in BP37 and other workflow records; full authoritative dataset checkpoint proof remains outstanding. |
| BP39-AT-04 Backup integrity and isolation | §2 integrity, isolation, encryption and access | Requirements are specified; no operational backup object integrity/isolated-copy evidence is supplied by the SQL acceptance file alone. |
| BP39-AT-05 Restore authorisation | §2 restore selection and authority/change record | Policy requirement exists; complete approval-gated restore execution is not demonstrated by the listed acceptance asset. |
| BP39-AT-06 Isolated restore | §2 isolated target and no overwrite of sole live copy | Required by source; no complete operational isolated restore drill evidenced here. |
| BP39-AT-07 Post-restore integrity | §2 schema, migration, identity, references, permissions and hidden truth validation | Bounded personnel restore acceptance exists; the full cross-domain reconciliation matrix remains open. |
| BP39-AT-08 Event reconstruction | §2 replay/reconstruction/idempotency | Existing BP15/BP16 and BP37 recovery work offers bounded integration evidence; no full event/projection rebuild across all domains is established. |
| BP39-AT-09 Domain continuity | §2 domain-owned post-restore validation | Personnel/case and temporal examples are bounded; custody, finance, participants, evidence and governance continuity need owner evidence. |
| BP39-AT-10 Recovery objectives | §2 measured RPO/RTO | No measured production or full operational RPO/RTO drill is evidenced. |
| BP39-AT-11 Failure and rollback | §2 failed restore isolation and corrective action | Failure/rollback is a source requirement; no complete end-to-end failure-injection/rollback report is established by the listed file. |
| BP39-AT-12 Recovery evidence | §16 recovery testing/evidence | SQL acceptance asset and bounded workflows exist, but scheduled restore drills and full BP43 criterion evidence remain outstanding. |

**Critical distinction:** the presence of `bp39_recovery_acceptance.sql` is not proof that a complete backup/restore operation has been executed. The source explicitly says operational backup execution is deferred and no production backup or restore has been performed. No production Neon action is taken.

**Compact gameplay completion (2026-12-10): COMPLETE.** The existing checkpoint manifest, isolated restore coordinator, BP38 domain-record manifest validation, explicit domain-owner gates and event-claim recovery contract satisfy the compact single-player recovery baseline. Focused BP39 contract run [48558952406](https://github.com/Joshuaogri/saltwater/actions/runs/48558952406) and full disposable PostgreSQL integration [48575197723](https://github.com/Joshuaogri/saltwater/actions/runs/48575197723) provide the evidence. The expanded 12-criterion provider-operated programme remains PARTIAL: physical backup/export, live PITR, production RPO/RTO, universal owner registration and production restore are not claimed. No Neon production operation was performed.

## 6. BP40 — Interface (10)

**Source:** `docs/blueprint/divisions/BP-40-INTERFACE.md`  
**Runtime:** `runtime/player_interface.py`  
**Tests:** `tests/pkg001/test_player_interface.py`

| Formal criterion | Source requirement anchor | Existing evidence / gap |
|---|---|---|
| BP40-AT-01 Text-first operation | Scope: essential text-first workflows | Tests cover help, commands, lookup, inspection, dispatch and lifecycle commands. Not every essential police workflow is connected. |
| BP40-AT-02 Role-aware presentation | Scope: player role/context and BP42 access boundary | Tests include authorised dispatch-console injection; comprehensive per-role filtering is not established. |
| BP40-AT-03 Clear state and next action | Command/result semantics and honest missing-adapter responses | Tests cover help/unknown commands and honest failures without adapters. Full domain response catalogue remains incomplete. |
| BP40-AT-04 Stable references | Search, person/property/business/address lookup | Tests cover address/business/property inspection. Full case/unit/record/location reference coverage is not shown. |
| BP40-AT-05 Error handling | Invalid command and safe correction rules | Tests cover malformed arguments/quotes and honest missing-provider errors. Restricted-data error leakage requires broader BP42 integration tests. |
| BP40-AT-06 Consequential confirmation | Source requirement: confirmation for irreversible/high-impact actions | No comprehensive confirmation/approval workflow is identified in the focused player-interface test list. |
| BP40-AT-07 Search and summaries | Search/source/status/time/uncertainty contract | Address/business/property lookup exists; complete source-version-linked summaries across domain records remain open. |
| BP40-AT-08 Pause and time | Read-only inspection while paused; no polling advancement | Tests cover read-only query non-mutation and start/pause/resume/quit freeze. |
| BP40-AT-09 Accessibility and usability | Text, keyboard, pagination, readable errors and low-bandwidth use | Basic text interaction exists; accessibility/usability acceptance is not comprehensively evidenced by these unit tests. |
| BP40-AT-10 Security and evidence | Hidden truth, NPC knowledge and restricted-output protection | Tests cover trusted bingo reveal injection and command boundaries; complete autocomplete/export/metadata/output-channel probes remain open. |

**Scope note:** this is a real compact player interface slice, not evidence that every police and simulation workflow is fully playable through the interface.

**Additional browser workspace evidence (2026-12-10):** BP01–BP44 now have domain-specific workspace profiles covering purpose, player decisions, NPC Director responsibilities, record families, lifecycle and related blueprints. Every BP section opens five detail views: purpose/scope, gameplay workflow, records/history, player/NPC roles and connected blueprints. BP32 retains its separate 14-school Academy catalogue. Focused run [48581396672](https://github.com/Joshuaogri/saltwater/actions/runs/48581396672) passed 56 Python interface tests, JavaScript syntax checks and nine browser catalogue/rendering tests. See [BP40-04 evidence](test-evidence/BP40-04-domain-specific-workspaces-run-0001.md). This improves navigation and explanatory depth but does not close any of the ten formal criteria by itself or prove live domain integration.


## 7. BP41 — Notifications and reporting (10)

**Source:** `docs/blueprint/divisions/BP-41-NOTIFICATIONS-AND-REPORTING.md`  
**Runtime:** `runtime/bp41_notifications_reporting.py`  
**Tests:** `tests/pkg001/test_bp41_notifications_reporting.py`

| Formal criterion | Source requirement anchor | Existing evidence / gap |
|---|---|---|
| BP41-AT-01 Notification identity | §14 notification/queue record fields; source event and recipient | Creation test covers stable notification creation and replay; full cross-domain source registry remains open. |
| BP41-AT-02 Authorised recipients | Recipient selection and BP42 permission requirements | A required injected BP42 authorizer now gates notification creation, delivery mutation, recipient interaction and notification/report reads. The reference service fails closed if the hook is absent, errors or denies. Recipient role/assignment/case policy semantics and durable BP42 provider composition remain incomplete. |
| BP41-AT-03 Preference and channel | Source scope: channel, preference, frequency and quiet periods | Compact baseline does not implement the full preference/channel policy. |
| BP41-AT-04 Delivery lifecycle | Queued/sent/delivered/failed/deferred/acknowledged/cancelled distinctions | Tests explicitly distinguish provider receipt from acknowledgement and prevent unknown delivery from being reported as success. Delivery-state mutation now requires an actor and BP42 authorization at the service boundary. Provider delivery execution remains deferred. |
| BP41-AT-05 Duplicate protection | Idempotency and concurrent delivery requirements | Creation/replay and idempotency conflict tests exist; provider-level concurrent delivery and persistent queue replay remain deferred. |
| BP41-AT-06 Content minimisation | Minimum disclosure and hidden-truth boundary | Report source-scope authorization/redaction remains, and BP42 authorization now gates report issue/read/history plus notification reads. Notification preview/channel redaction and durable recipient-specific output enforcement remain partial. |
| BP41-AT-07 Report provenance | §14 report fields: format, scope, actor, authorization, redactions, result and audit reference | Tests cover versioned reports, source validation and redaction approval. |
| BP41-AT-08 Reconciliation | Source scope: aggregates and partial/stale/missing/estimated data | Partial reports are explicit; full reconciliation to all canonical source domains is not evidenced. |
| BP41-AT-09 Pause and persistence | Deferred persistent queue/dead-letter replay; BP37 time | In-memory lifecycle and BP42 service-boundary hooks exist. Persistent queue, dead-letter replay, pause integration, production BP42 provider composition and BP39 recovery remain deferred. |
| BP41-AT-10 Evidence | BP43 test/evidence requirements | Eleven focused tests cover fail-closed authorization on creation and protected reads in addition to lifecycle/redaction behaviour. All eleven passed in `fast-notifications-reporting` within fast-feedback run `48355550252` on commit `97aa8909a8a6c826d8adbdf32e052ffaadd96881`. This is bounded in-memory reference-adapter evidence, not durable PostgreSQL or division-wide acceptance. |

**Source status:** the compact reference baseline includes fail-closed BP42 authorization hooks for notification/report operations. Its eleven focused tests passed in run `48355550252` on commit `97aa8909a8a6c826d8adbdf32e052ffaadd96881`. The authorizer is injected and the durable BP42 provider is not wired into a production BP41 composition root. Scheduled/escalating rules, external providers, persistent queues/dead-letter replay, complete dashboard/metrics and BP40 presentation wiring remain deferred. BP41 remains PARTIAL; no division-wide completion is claimed.

## 8. BP42 — Security and permissions (14)

**Source:** `docs/blueprint/divisions/BP-42-SECURITY-AND-PERMISSIONS.md`  
**Runtime:** `runtime/bp42_game_access.py`, `runtime/postgres_security.py`, `runtime/security.py`  
**Tests:** `tests/pkg001/test_bp42_game_access.py`, `tests/pkg001/test_postgres_security.py`, `tests/pkg001/security_boundary.sql`, `tests/pkg001/bp42_decision_scoped_permission_reader_acceptance.sql`, `tests/pkg001/bp42_delegated_authority_acceptance.sql`

| Formal criterion | Source requirement anchor | Existing evidence / gap |
|---|---|---|
| BP42-AT-01 Default deny | §2 principles; §4 principal/session; authorization boundary | Tests cover default deny and explicit allow/deny. |
| BP42-AT-02 Actor and role context | §2 actor separation; §4 principal/session and active persona | Tests constrain accepted player/Director actor shapes and actor separation; full assignment/unit/case/purpose matrix remains broader. |
| BP42-AT-03 Action-level control | §2 all operations; §5 grants and lifecycle | Runtime exposes decisions and grants; exhaustive action matrix across all divisions is not evidenced. |
| BP42-AT-04 Record and field scope | §3 scope: record/field/case/participant/unit/classification restrictions | `GameAccessPolicy.filter_fields` and `require_fields`, plus session-backed equivalents in `AuthorizationService`, now authorize each field independently and fail closed. BP16 owner reads also require source grants before decoding. Focused field and source-denial tests passed in BP42 workflow run `48375117678` on `ceefe06a`. Full domain-specific classification matrix remains to be reconciled. |
| BP42-AT-05 Purpose limitation | §2 purpose and scope context | PostgreSQL grant provider tests include action, purpose and scope filtering; complete domain coverage remains open. |
| BP42-AT-06 Separation of duties | §2 least privilege; §5 grant approval | Existing BP07/BP30 durable controls retain proposer/approver/executor separation. The simple BP42 delegation API additionally rejects self-delegation and requires an explicit `delegate_authority` grant from the issuer. Tests cover the self-delegation denial and scoped issuer authority. Independent approval/execution separation is still domain-owned; not every restricted workflow is yet wired to one shared approval path. |
| BP42-AT-07 Temporary/delegated authority | §5 grant states, effective period, expiry and revocation | The simple game-policy API now issues scoped delegations with issuer, recipient, action, resource, purpose, start/end, immutable ID and immediate issuer-controlled revocation; expired/revoked authority is denied and IDs cannot be reused. The PostgreSQL migration `0073_bp42_delegated_authority_lifecycle.sql` now adds SECURITY DEFINER issue/revoke functions, issuer and recipient binding, exact action/resource/purpose scope, a 30-day maximum, effective dates, immutable delegation records, linked permission grants and append-only audit. Disposable PostgreSQL acceptance verifies recipient scope, expiry, issuer-only revocation, duplicate-revocation denial, self-delegation denial, missing issuer authority and least-privilege ACLs. `PostgresDelegatedAuthorityStore` exposes the same SQL boundary to trusted Python callers. The focused SQL and Python adapter workflow `48378235128` passed on `17fa34f2`. Cross-domain subdelegation remains intentionally unsupported; no parent can delegate onward. |
| BP42-AT-08 NPC/player separation | §2 player/NPC identity and hidden/private information | Tests cover player and Director actor separation; full NPC knowledge projection across all domains is not evidenced. |
| BP42-AT-09 Hidden-truth firewall | §2 exact bingo gate | Test explicitly covers player-only hidden truth and exact bingo. |
| BP42-AT-10 Output enforcement | §2 commands/search/reports/notifications/maps/media/exports/errors | BP10's field-activity readers and BP12's incident list/inspect/location projections apply BP42 session-backed per-field authorization; BP11 composition injects the same authorization service into communications and CAD services. BP16's shared output gateway gates dialogue, search, count, cache, media, report, notification, export and visualisation channels; search/count/cache/media/report/notification/export/visualisation require explicit source references and per-source BP42 reads. Hidden-truth keys are rejected recursively. BP41 notification creation separately requires both source-read and recipient-scoped create permission through the real BP42 authorizer. The BP16 and BP41 focused suites passed in `48375117621` on `ceefe06a`. Remaining domain-specific outputs must adopt the same gate. |
| BP42-AT-11 Sensitive data handling | §2 and §3 classification/sensitive data controls | Default-deny personal health/care and BP03 profile tests exist; complete witness, safeguarding, intelligence, personnel and legal matrix remains open. |
| BP42-AT-12 Audit and review | §2 attributable audit; §4 session correlation | Allow/deny decisions, field checks, delegation issuance and revocation append attributable BP42 audit events; failed audit writes fail closed in the session-backed service. The PostgreSQL acceptance checks protected function ACLs, expiry and revocation. Grant review, override and emergency-access lifecycle remains domain-owned and incomplete. Delegation lifecycle SQL, audit and the Python adapter passed disposable run `48378235128`. |
| BP42-AT-13 Integration enforcement | §2 service-boundary enforcement; §3 cross-division contracts | Selected live integrations exist in BP06 personnel readers, BP08 unit roster readers, BP10 field-activity/operations readers, BP11 communications services, BP12 incident list/inspection/intake and field-redaction service, BP16 investigation/output/owner reads, BP30 governance authority, BP36 PostgreSQL authorization, and BP41 notifications/reports. BP42 now exposes one reusable game-policy authorizer and source gate. A full inventory proving every protected BP01–BP44 operation uses it has not yet passed; several BP11 standalone dispatch-assignment and other domain-owned entry points still require explicit boundary review. This criterion remains PARTIAL. |
| BP42-AT-14 Adversarial evidence | §2 deny-by-default and hidden-truth principles; §19 acceptance catalogue | Focused tests now cover player/NPC separation, exact reveal trigger, explicit deny precedence, field denial, hidden-truth output rejection, duplicate/invalid sources, self-delegation, scope, expiry, issuer-only revocation, duplicate revocation, session expiry/revocation and database ACLs. Focused SQL and Python workflow `48378235128` passed; full cross-domain concurrency/recovery and every division's protected path remain outstanding. |

**Status:** BP42's compact shared policy, field/output gates, in-memory and durable PostgreSQL delegation lifecycle, and focused disposable acceptance are implemented and passing. BP42 remains **PARTIAL**, not VERIFIED: a complete BP01–BP44 protected-operation adoption audit, full NPC knowledge projection, sensitive-data matrix and cross-domain adversarial/recovery evidence remain. The 14-criterion catalogue is unchanged; the new durable delegation API does not imply universal enforcement.

## 9. BP43 — Testing and quality assurance (12)

**Source:** `docs/blueprint/divisions/BP-43-TESTING-AND-QUALITY-ASSURANCE.md`  
**Runtime:** `runtime/bp43_quality_assurance.py`  
**Tests:** `tests/pkg001/test_bp43_quality_assurance.py`, `tests/pkg001/test_bp16_bp43_evidence_reconciliation.py`

| Formal criterion | Source requirement anchor | Existing evidence / gap |
|---|---|---|
| BP43-AT-01 Traceability | §§2–5 requirements, test taxonomy and canonical artefacts | Register requires owner and requirement; cross-blueprint catalogue reconciliation remains incomplete. |
| BP43-AT-02 Evidence integrity | §§2 and 6 reproducibility and verification record | Tests require execution evidence and timezone provenance; complete workflow/artifact/checksum ingestion is not established by the compact register alone. |
| BP43-AT-03 Status accuracy | §6 lifecycle distinction | Tests block missing/failed evidence and require exact version; dashboard/source reconciliation across all divisions remains open. |
| BP43-AT-04 Fast feedback | §2 reproducibility and focused test execution | Main-branch fast-feedback workflow and independent focused test groups exist; actual latest run must be checked, not assumed. |
| BP43-AT-05 Integration coverage | §3 cross-system contract ownership | Selected integration suites exist; full cross-division boundary coverage is incomplete. |
| BP43-AT-06 Database verification | §4 test taxonomy; §9 environments | Disposable PostgreSQL acceptance assets exist; complete schema/transaction/concurrency/rollback matrix is not proven by the register unit tests. |
| BP43-AT-07 Adversarial testing | §4 negative/adversarial/security families; §13 | Selected security and hidden-truth tests exist; full adversarial matrix remains open. |
| BP43-AT-08 Scale testing | §15 performance/resilience/operational testing | No full population/record/queue/search/report scale run is established by the compact register tests. |
| BP43-AT-09 Regression protection | §2 regression preservation | Register and repository suites exist; the catalogue reduction itself preserves detailed source/test assets. Exact before/after assertion equivalence needs separate evidence. |
| BP43-AT-10 Failure/recovery testing | §15 recovery and resilience; BP39 interface | Bounded BP39 and domain recovery assets exist; complete failure-injection/restore suite remains outstanding. |
| BP43-AT-11 Reproducibility | §2 reproducibility and current-commit evidence | Tests require execution provenance and append-only retries; stale/cancelled/skipped workflow ingestion needs complete operational verification. |
| BP43-AT-12 Release gate | §6 verification and quality gate | Tests require missing, failed, blocked, skipped and NOT_APPLICABLE tests to block release unless a BP44 exception is explicitly authorised. The compact register has no exception-reference field and therefore fails closed for NOT_APPLICABLE. The all-division mapping remains incomplete. |

**Source status:** compact evidence-register baseline implemented; full programme and criterion acceptance remain PARTIAL. A register's own tests do not constitute proof that all divisions are tested.

## 10. BP44 — Configuration and change control (12)

**Source:** `docs/blueprint/divisions/BP-44-CONFIGURATION-AND-CHANGE-CONTROL.md`  
**Runtime:** `runtime/bp44_change_control.py`  
**Tests:** `tests/pkg001/test_bp44_change_control.py`

| Formal criterion | Source requirement anchor | Existing evidence / gap |
|---|---|---|
| BP44-AT-01 Canonical baseline | §§2, 4–5 canon, authority hierarchy and artefact registry | Runtime supports versioned immutable decisions/configuration snapshots; complete 44-division authoritative artefact registry remains broader. |
| BP44-AT-02 Change request | §§5 and change lifecycle: reason, scope, owner and affected divisions | Test requires reason, scope and affected divisions. |
| BP44-AT-03 Impact analysis | §3 scope: dependencies, data, security, migration, recovery and player experience | Test enforces impact assessment before approval; full impact domain completeness is not established by one unit test. |
| BP44-AT-04 Approval authority | §§2 and 4 authority hierarchy; explicit user approval | Tests enforce approval order and explicit user approval for canon/database writes. |
| BP44-AT-05 Additive-first rule | §2 canon and §3 change governance | Existing test assets cover preservation/approval principles; dedicated exhaustive additive-vs-destructive migration tests are not listed. |
| BP44-AT-06 Version and history | §5 stable IDs and immutable history | Tests require content-hash-bound approval and immutable decisions. |
| BP44-AT-07 Catalogue governance | Fixed 44 divisions; formal catalogue authority | This catalogue has 12 criteria for BP44 and max 14 across BP17–BP44. The runtime test validates configuration keys, not all 28 catalogue counts by itself. |
| BP44-AT-08 Configuration validation | §6 configuration catalogue and snapshots | Tests cover validation, mandatory keys and duplicate-key rejection. |
| BP44-AT-09 Environment controls | §2 canon; write restriction; environment separation | Test explicitly requires user approval for database writes; no production Neon write is made. Full environment-profile controls remain broader. |
| BP44-AT-10 Release and rollback | §3 release/migration governance | Test requires implementation, verification and release evidence not be skipped; complete rollback execution evidence remains open. |
| BP44-AT-11 Completion integrity | §5 lifecycle and authority hierarchy | Test blocks skipping implementation/verification/release evidence; cross-division completion audit remains open. |
| BP44-AT-12 Audit and reconciliation | §4 artefact authority; §5 versioned requirement disposition | Immutable decisions are tested; full BP43/dashboard/division-register three-way reconciliation remains outstanding. |

**Source status:** the specification labels the compact in-memory governance baseline implemented while the full programme remains PARTIAL. The focused tests cover the core change-order/approval/configuration invariants, not the entire change-control lifecycle.

## 11. Cross-blueprint test inventory and overlap decisions

| Shared asset | Appropriate mapped scope | What it does not prove |
|---|---|---|
| `tests/pkg001/test_temporal.py` | BP37 calendar/timezone and temporal configuration | All schedule recurrence, domain deadline and durable recovery requirements. |
| `tests/pkg001/test_scheduling.py` | BP37 due queue, owner handler, pause, retry, recurrence, idempotency | Every BP05–BP41 domain scheduler or complete durable queue recovery. |
| `tests/pkg001/test_temporal_postgres.py` and temporal SQL acceptance | BP37 active configuration reader/disposable database boundary | Production Neon connectivity or complete BP37 database rollout. |
| `tests/pkg001/test_bp38_record_store.py` | BP38 compact record, typed-reference and correction contract | Full relational schema, outbox, concurrency, all domain constraints or production rollout. |
| `tests/pkg001/bp39_recovery_acceptance.sql` | BP39 bounded checkpoint/claim recovery acceptance | A complete operational backup, isolated restore drill or measured RPO/RTO. |
| `tests/pkg001/test_player_interface.py` | BP40 command parser, read-only query, pause and selected adapters | Complete essential workflow coverage or every BP42 output channel. |
| `tests/pkg001/test_bp41_notifications_reporting.py` | BP41 notification/report compact lifecycle and redaction | Persistent queue, provider integration, full scheduling or all recipients/channels. |
| `tests/pkg001/test_bp42_game_access.py`, `test_postgres_security.py` | BP42 compact policy and selected durable session/grant/audit boundaries | All 44-division access enforcement or full sensitive-record/output matrix. |
| `tests/pkg001/test_bp43_quality_assurance.py` | BP43 evidence-register invariants | Actual execution/pass of all mapped division tests. |
| `tests/pkg001/test_bp44_change_control.py` | BP44 change approval, immutable decision and configuration baseline | Full governance registry, migration release and rollback operation. |

**Safe rationalisation:** share fixtures, clock/session/identity harnesses and disposable PostgreSQL setup where equivalent. Retain independent assertions for each domain's authority, confidentiality, state transition, persistence, recovery and failure behaviour. Do not delete or merge independent security, concurrency, migration, backup/restore or release-gate checks merely because they share infrastructure.

## 12. Open reconciliation items before division-wide completion

1. BP36: `runtime/bp36_postgres.py` now provides BP42-gated transactional relationship/household creation, membership addition/ending and protected reads for relationship, household/current membership leaves and exact membership history. Membership ending appends a successor version; re-entry continues the same chain, preserving one current leaf per household/person without mutating prior records. All four write operations serialize idempotency-key checks with transaction-scoped advisory locks, return exact replays and reject conflicting key reuse. Seventeen isolated fake-connection tests cover write/read boundaries, denial, replay, rollback and membership history. The disposable PostgreSQL proposal-application and real lifecycle integration gate passed in GitHub Actions run `48338053033` at commit `f27a7c8cae188513442ad84746e5d87e768923aa`; this is isolated database evidence, not a production migration. Optional player-side durable BP42 composition is now available through the application when a trusted credential resolver is injected; the expanded real PostgreSQL BP42 integration is pending. NPC Director service-principal mapping, BP39 isolated restore, BP04 endpoint validation, BP15/BP16 case relevance and NPC Director task/dialogue consumption remain open.
2. BP37: reconcile detailed scheduling/recurrence/exception/occurrence-history requirements against the compact implementation; complete owner-handler and durable queue recovery evidence.
3. BP38: establish complete owner/schema/transaction/outbox/search/security/migration matrix with disposable PostgreSQL evidence; production Neon remains untouched unless explicitly authorised.
4. BP39: approve an operational policy and execute a measured, isolated, authorised backup/restore drill before claiming operational recovery completion.
5. BP40: complete essential player-facing police workflows, consequential confirmations, role filtering, accessibility and output-channel security.
6. BP41: reconcile contradictory source status text; complete persistent queues, provider adapters, preference/quiet-period rules, pause/recovery and BP40 wiring.
7. BP42: complete central enforcement across all relevant commands, domain services, search, summaries, reports, notifications, exports, NPC outputs and recovery.
8. BP43: map every formal criterion to executable tests and exact current-commit run evidence; complete scale, adversarial, integration and restore coverage.
9. BP44: reconcile the authoritative artefact registry, catalogue/dashboard/register, release/rollback evidence and all change lifecycle stages.

## 13. Verification disposition

This document is a source-to-catalogue crosswalk, not a test run. It does not mark any criterion PASS and does not promote any BP36–BP44 blueprint to COMPLETE. The listed focused test files and runtime modules were found on `main`; the expanded BP36 lifecycle evidence is recorded in PKG-001 run `48344527956`. No production Neon operation or Vercel deployment is part of this work.

## 2026-12-10 compact baseline verification update

This status update records focused evidence added or rechecked after the original crosswalk. A compact baseline pass does not imply every formal criterion or full division programme is complete.

| Blueprint | Current compact status | Evidence / remaining boundary |
|---|---|---|
| BP36 Relationships and Social Context | COMPLETE — compact baseline | Existing append-only relationship, BP42 authorization and disposable PostgreSQL lifecycle evidence: [48344527956](https://github.com/Joshuaogri/saltwater/actions/runs/48344527956). Expanded social-group/NPC knowledge integrations remain deferred. |
| BP37 Time and Scheduling | COMPLETE — compact baseline | Existing kernel clock, scheduler and Simulation Director tests: [48352945893](https://github.com/Joshuaogri/saltwater/actions/runs/48352945893); pause-boundary disposable PostgreSQL acceptance: [48351891847](https://github.com/Joshuaogri/saltwater/actions/runs/48351891847). Advanced schedule administration/recovery remains deferred. |
| BP38 Records and Databases | PARTIAL — record contract VERIFIED | Compact append-only record contract passed [48558665712](https://github.com/Joshuaogri/saltwater/actions/runs/48558665712). Fourteen formal criteria, durable production rollout and full database integrations remain open. |
| BP39 Persistence and Recovery | PARTIAL — recovery contract VERIFIED | Recovery adapter tests passed [48558952406](https://github.com/Joshuaogri/saltwater/actions/runs/48558952406). Operational backups, live Neon PITR and production restore evidence remain open. |
| BP40 Interface | PARTIAL — compact interface VERIFIED | Command, workspace, interface and safe-error regressions passed [48559583590](https://github.com/Joshuaogri/saltwater/actions/runs/48559583590). Full formal criteria, universal BP42 coverage and accessibility remain open. |
| BP41 Notifications and Reporting | PARTIAL — compact reference service VERIFIED | Eleven focused tests passed [48559783768](https://github.com/Joshuaogri/saltwater/actions/runs/48559783768). Durable provider queues, channel integration and full operational reporting remain open. |
| BP42 Security and Permissions | PARTIAL — compact game-access baseline VERIFIED | Single-player/NPC Director actor, default-deny, scoped grants, field filtering and exact hidden-truth trigger passed [48559951428](https://github.com/Joshuaogri/saltwater/actions/runs/48559951428). Full domain-by-domain integration and durable policy administration remain open. |
| BP43 Testing and Quality Assurance | PARTIAL — compact evidence register VERIFIED | QA register and BP16/BP43 evidence reconciliation passed [48560103184](https://github.com/Joshuaogri/saltwater/actions/runs/48560103184). Full 44-blueprint execution/coverage programme remains open; specification approval is pending. |
| BP44 Configuration and Change Control | PARTIAL — compact change-control baseline VERIFIED | Change-control register tests passed [48560237282](https://github.com/Joshuaogri/saltwater/actions/runs/48560237282). Full formal criteria and specification approval remain open. |

No production Neon write, migration, seed, import or upload was performed by these updates.


**BP40 follow-on evidence (2026-12-10):** Blueprint overview and nested section-detail pages now link contextually to existing screens: BP02 map; BP04 property/business/organisation directories; BP32 Academy/training; BP38 record search; BP40 player console; BP43 acceptance/evidence. [Run 48582035136](https://github.com/Joshuaogri/saltwater/actions/runs/48582035136) passed all 11 browser/catalogue/rendering tests, including route-target validation. This is navigation integration, not a claim of broader live domain-service coverage. See [BP40-04 evidence](test-evidence/BP40-04-domain-specific-workspaces-run-0001.md).


**BP40 accessibility increment (2026-12-10):** Added skip-to-content, visible keyboard focus, active-page semantics and focus transfer after route changes. [Run 48582417935](https://github.com/Joshuaogri/saltwater/actions/runs/48582417935) passed all 12 browser/catalogue/rendering tests, including keyboard navigation checks. This does not claim formal WCAG certification. See [BP40-04 evidence](test-evidence/BP40-04-domain-specific-workspaces-run-0001.md).


**BP40 local console increment (2026-12-10):** The player console now runs a bounded set of local navigation commands and explicitly rejects unconnected gameplay commands without simulating outcomes. Nested pages preserve active blueprint context. [Run 48583074044](https://github.com/Joshuaogri/saltwater/actions/runs/48583074044) passed all 14 browser/catalogue/rendering tests. This is not an authoritative runtime command bridge. See [BP40-04 evidence](test-evidence/BP40-04-domain-specific-workspaces-run-0001.md).
