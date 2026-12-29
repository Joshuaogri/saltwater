# BP-37 — Time and Scheduling

> **Binding population policy — SW-CANON-003 (2026-12-17):** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum. Every valid living person is counted once in BP-03's canonical ledger; case and custody links never create duplicate identities.


**Project:** Saltwater  
**Division:** BP-37 of the fixed 44-division master structure  
**Version:** 1.0  
**Specification status:** IMPLEMENTED_COMPACT_BASELINE — detailed expansion items remain deferred  
**Implementation:** IMPLEMENTED_COMPACT_BASELINE — canonical tick clock, player-presence/pause freeze, deterministic schedule queue, owner-handler delegation, retry/expiry/recurrence, configurable calendar/timezone conversion and read-only clock projection are implemented. A token-bound pre-handoff pause-boundary claim release is implemented and verified by fast-feedback and disposable PostgreSQL acceptance.
**Test execution:** BP37-01/02/03 foundations tested; disposable PostgreSQL workflow 47375247745 passed temporal configuration, checkpoint/recovery, Gregorian date reader and BP32 academy age integration.
**Verification:** BP37 time-and-scheduling fast-feedback passed in run [48352945893](https://github.com/Joshuaogri/saltwater/actions/runs/48352945893) on commit `146d579e`. The disposable PostgreSQL BP37 pause-boundary proposal and SQL acceptance passed within full PKG-001 run [48351891847](https://github.com/Joshuaogri/saltwater/actions/runs/48351891847) on commit `d3919bda`. No Neon access or writes are part of this work.
**Production Neon status (2026-12-28):** BP37 migrations 0001–0022 (22/22) are installed and checksum-verified. One temporal configuration, one activation and one active-configuration row are present. The BP34/BP36 production workflow `52339767866` re-verified BP37 and BP39 after the global schema advanced to v25. World tick remains 0; no offline progression occurred.  
**Authority:** Saltwater master blueprint, original 52-division source and authoritative 52→44 crosswalk.  
**Database status:** The BP37 owner migration chain and temporal configuration are installed in production Neon. This specification authorises no additional unreviewed schema, seed, import or other database write.

## 1. Purpose

BP-37 defines the single authoritative in-world clock, calendar, temporal model, schedule catalogue, recurrence rules, due-event eligibility and temporal query semantics. It provides one consistent basis for dates, times, intervals, deadlines, shifts, opening hours, appointments, hearings, custody reviews, travel plans, maintenance, deliveries, public events and historical chronology.

Time is part of the fictional simulation, not a reflection of the user's device clock. When the player leaves, closes the game or otherwise pauses the simulation, all simulation time and all time-dependent world activity freeze. On return, the world resumes from the exact committed point. There is no offline catch-up.

BP-37 owns canonical time and scheduling services. It does not own the meaning, authority or business logic of the actions scheduled. Domain owners define and validate their own actions; BP-35 coordinates runtime execution.

## 2. Scope and exclusions

Included:
- Canonical simulation clock and monotonic advancement.
- Fictional calendar, timezone and civil-time rules.
- Timestamp, interval, precision and uncertainty semantics.
- Pause/resume temporal invariants and committed time watermarks.
- One-off, recurring and exception schedules.
- Due queues, ordering, priorities, dependencies, expiry and retry metadata.
- Scheduling interfaces for people, businesses, police, courts, custody, services and infrastructure.
- Temporal history, effective time, recorded time and correction lineage.
- Replay, recovery, audit, access controls and operational observability.

Excluded:
- Domain-specific authority or policy for employment, police rosters, opening hours, court listings, custody, sentence calculation, healthcare or dispatch.
- Event-processing engine ownership and general NPC decision-making.
- Person, business, asset, case or location identity.
- Real-world wall-clock timers that progress the fictional world while paused.
- Unbounded continuous simulation of every person or business.

## 3. Binding Saltwater canon

1. One sovereign city-state, one playable city and one bounded jurisdiction.
2. Living population is uncapped and counted once across all roles. BP-03 owns the canonical ledger.
3. At least 10,000 businesses; BP-04 owns business identity and status.
4. Police is the deepest simulation; other domains are proportionate.
5. Text-first interface is complete without optional graphics.
6. No world-time advancement while the player is outside the simulation.
7. No offline catch-up, hidden deadlines, NPC actions, queue execution, sentence progression or environmental progression.
8. A materially case-relevant person is permanently promoted to full persistent detail; never downgrade or erase them.
9. Hidden offender/accomplice truth remains protected until the player types exactly bingo. No time or schedule feature may expose it or suggest investigative next steps.
10. Compress storage representation, never meaning, provenance, chronology or audit.
11. Neon writes require separate explicit user approval after storage baseline, incremental estimate and projected total are reported.

## 4. Ownership and authority

| Division | Authoritative responsibility | BP-37 contract |
|---|---|---|
| BP-01 | Canon, player agency and global rules | Enforce no-offline-progression invariants |
| BP-03 | Person identity, lifecycle and population | Reference canonical person IDs; never duplicate identities |
| BP-04 | Businesses, organisations, property and opening-hour policy | Provide schedules and canonical business references |
| BP-07 | Career and service-credit policy | Consume canonical time |
| BP-08 | Police rosters, shifts, deployment and availability | Own police duty schedules and assignment |
| BP-11/BP-12 | Emergency communications and incidents | Own dispatch and incident chronology |
| BP-14 | Hidden occurrence truth and generation | Never disclose hidden truth through time data |
| BP-26 | Custody authority and custody clock policy | Own custody-specific rules |
| BP-27/BP-28 | Legal process and court adjudication | Own legal deadlines, listings and hearings |
| BP-29 | Sentence and correctional execution | Own sentence calculation and execution |
| BP-33 | Employment, contracts, attendance and leave | Own employment schedules and attendance policy |
| BP-35 | Simulation runtime and event execution | Coordinate pause/resume and invoke owner handlers |
| BP-36 | Relationships and social context | Supply social schedules and relationship history |
| BP-37 | Canonical clock, calendar and scheduling | Own shared temporal services and schedule semantics |
| BP-38/BP-39 | Records and persistence | Validate contracts; persist and recover time state |
| BP-42/BP-43/BP-44 | Security, QA and configuration | Enforce access, tests and controlled configuration |

A schedule is not authority to perform an action. BP-37 may make an occurrence eligible, but only the owning domain may validate and commit the action.

## 5. Temporal model

The canonical clock has one authoritative simulation instant and a monotonically increasing committed advancement sequence. Its snapshot includes canonical instant, configured fictional timezone and offset, local civil date/time, calendar identity/version, runtime pause state, committed advancement watermark, precision and ordering metadata.

The system distinguishes:
- **Occurred time:** when the event happened in-world.
- **Effective time:** when a fact or state is considered effective.
- **Observed time:** when an actor or system observed it.
- **Recorded time:** when the simulation recorded it.
- **Committed time:** when the durable transaction committed.
- **Source time:** time supplied by an external or documentary source.

These values are not interchangeable. A record entered later does not mean the underlying event happened later. A source timestamp is not trusted without provenance and timezone/precision context.

## 6. Calendar and timezone

The fictional calendar and timezone are versioned configuration. The implementation must define date arithmetic, month lengths, leap rules, weekdays, seasons if used, civil-time transitions if configured, and local-time ambiguity handling. No host device timezone or wall clock may silently define the game calendar.

Historical timestamps retain the calendar/timezone interpretation under which they were recorded. A configuration change affects future interpretation only unless a separately authorised correction is recorded. Date-only, approximate and uncertain times remain so; the system must not invent seconds or exact instants.

## 7. Clock lifecycle and advancement

Clock states are coordinated with BP-35 runtime states: paused, active, advancing, recovering and safe-halted. Only an explicit authorised active-time advancement can move the clock. Every advancement is validated, bounded, sequenced, attributable and committed atomically with its watermark.

Time cannot move backwards through ordinary play. Corrections are separate records preserving the prior value, reason, authority and lineage. Concurrent advancement attempts must serialize or reject; they must never double-advance. Failed advancement leaves the last committed state intact.

## 8. Pause and resume

Pause freezes the canonical clock and all simulation-owned activity. This includes NPC plans, travel, conversations, shifts, dispatch, investigations, business operations, deliveries, appointments, hearings, custody reviews, legal deadlines, sentence progression, weather, daylight, tides, maintenance and social events.

Real-world elapsed time while paused is irrelevant. On resume, the simulation continues from the last committed watermark. It does not calculate elapsed offline time, replay missed wall-clock intervals, trigger overdue activity or manufacture NPC actions. Events become eligible only as the resumed simulation clock advances to their due times.

External messages arriving while paused follow an explicit ingress policy. They may be retained as external inputs for later authorised processing, but cannot silently mutate world state or advance time.

## 9. Schedule catalogue and record contract

A schedule record minimally identifies:
- Stable schedule ID and owner domain.
- Schedule type and lifecycle status.
- Canonical subject/resource references.
- Start, end, due or recurrence definition.
- Timezone/calendar version and precision.
- Recurrence and exception rules where applicable.
- Dependencies and priority class.
- Creation/modification actor, reason and authority.
- Version, provenance and audit lineage.
- Execution policy, expiry policy and idempotency key.

Schedule types include appointments, attendance, employment shifts, police duties, business opening hours, public transport timetables and scheduled service runs, court hearings, custody reviews, legal deadlines, sentence milestones, maintenance, deliveries, healthcare, public events, travel plans, recurring routines and social gatherings. This catalogue does not transfer domain ownership to BP-37.

## 10. Recurrence, exceptions and versions

One-off schedules and recurrence definitions are distinct. Recurrence rules generate bounded occurrences within an active horizon; they must not materialise unlimited future rows. Calendar arithmetic is deterministic and handles month ends, leap days and configured civil-time transitions.

Exceptions may skip, move or replace an occurrence only within defined scope. Schedule edits create new versions and preserve the prior definition. Completed historical occurrences are never rewritten by a future schedule edit. Cancellation, suspension, rescheduling and reinstatement are explicit auditable transitions.

## 11. Due queue and event ordering

An occurrence becomes eligible only when canonical simulation time reaches its due instant and all prerequisites are satisfied. Ordering uses due instant, owner-defined priority class, causal dependency and stable sequence/tie-break rules. Priority cannot bypass causal prerequisites or domain authority.

The queue is a derived operational projection, not the authoritative schedule record. It can be rebuilt from versioned schedule definitions and committed event history. Queue rebuilding must not reorder dependent work or duplicate already committed actions.

## 12. Execution contract

BP-37 supplies an eligible occurrence to BP-35. BP-35 invokes the owning domain's validated handler. The owner rechecks current state, authority, resource availability, permissions and prerequisites before committing. An idempotency key prevents duplicate action if a worker retries.

Execution results distinguish committed, rejected, deferred, expired and failed. Each result retains schedule ID, occurrence ID, owner, attempt, source event, reason and retry policy. The scheduler cannot compensate for a domain action by directly mutating domain state. Compensation belongs to the owner.

## 13. Deadlines and overdue work

A deadline is a domain-owned obligation with a BP-37 due-time reference. It does not elapse while paused. Extensions, suspensions, completion, cancellation, expiry and breach are explicit owner-authorised transitions. BP-37 provides temporal comparison and ordering but does not decide legal consequences, custody authority, employment discipline or case outcomes.

No missed or overdue event is silently executed as though it occurred during a paused interval. Overdue status derives only from active simulation time and the owning domain's policy.

## 14. Person, business and resource availability

Schedules reference canonical entities. They do not duplicate identities or prove attendance. Person availability is computed from authoritative domain records, including employment, leave, custody, training, deployment, health or other applicable state. Conflicting claims are surfaced to the relevant owner.

BP-37 does not own police rosters, employment shifts, business opening-hour policy, property occupancy, custody status, court listing or resource inventory. It must not infer that a person is physically present merely because an appointment exists. Actual attendance, travel and access require their own authoritative events.

## 15. Historical chronology and uncertainty

Temporal records preserve occurrence, observation, recording, effective and commit times where relevant. External device clocks may drift; their source time, measured offset and uncertainty are retained. Unknown timezone, date-only evidence and approximate time ranges remain unresolved or approximate.

Intervals use consistent boundary semantics. Open-ended intervals remain open. Invalid ranges are rejected or retained as explicitly flagged source errors. Historical reconstruction uses schedule versions and event records valid at the requested time.

## 16. NPC and world activity

NPCs may have schedules and routines, but BP-37 does not grant omniscient knowledge or decide their choices. NPCs know only what they observed, were told or lawfully accessed. Scheduled attendance is not proof of actual attendance. Social, employment and family schedules may inform availability but cannot deterministically dictate crime, guilt or testimony.

All NPC and ambient activity freezes with the simulation. Relevance-based activation and scheduled wake-ups avoid polling all 10,000 people continuously. Case-relevant facts and persons are never aggregated away.

## 17. Privacy and permissions

Sensitive schedules may reveal a person's location, health, relationships, safeguarding status, witness protection, informant handling or police deployment. Reads, exports and changes follow BP-42. Unauthorised users and NPCs must not infer protected locations or routines from schedule projections.

Administrative override requires defined authority, reason and audit event. A schedule's existence does not imply that every user may view its details. Reports expose only the minimum permitted temporal detail.

## 18. Inputs and outputs

**Inputs:** authorised schedule create/update/cancel commands; owner-domain references; canonical time advancement; calendar/timezone configuration; dependency events; pause/resume state; external timestamps with provenance; recovery watermarks.

**Outputs:** canonical time snapshot; validated schedule record/version; occurrence projections; due/blocked/expired queue entries; temporal comparisons; execution eligibility events; audit and diagnostics; read-only calendar/timeline projections.

All outputs include stable references and preserve owner attribution. BP-37 emits no domain outcome by itself.

## 19. State transitions

Schedule lifecycle: DRAFT → VALIDATED → ACTIVE → OCCURRENCE_DUE → EXECUTION_PENDING → COMMITTED, REJECTED, DEFERRED, FAILED or EXPIRED. Cancellation, suspension and supersession are explicit transitions. Recurring definitions remain distinct from occurrence lifecycle.

Clock lifecycle is coordinated with BP-35: PAUSED ↔ ACTIVE, with guarded ADVANCING, RECOVERING and SAFE_HALTED operational states. A failed transition cannot leave a partially advanced clock.

## 20. Invariants

- Exactly one authoritative in-world clock and calendar configuration.
- No simulation time or scheduled world activity progresses while paused/outside the game.
- No offline catch-up and no wall-clock-derived advancement.
- Monotonic committed time and stable event ordering.
- Due events never execute early.
- A schedule does not confer domain authority.
- Owner validation occurs immediately before action commit.
- Idempotent execution prevents duplicate side effects.
- Historical versions, source time, uncertainty and correction lineage are preserved.
- No schedule implies attendance, presence, consent or knowledge.
- No hidden truth or investigative hints are disclosed.
- Population and business invariants remain owned by BP-03/BP-04.
- No Neon write is authorised.

## 21. Storage and performance

Use compact schedule definitions and bounded occurrence projections. Store immutable changes and source events once; derive queue/calendar views. Use stable IDs, compact enumerations, indexed owner/status/due-time/priority fields and bounded payloads. Avoid duplicating names, addresses, biographies or domain facts.

Do not poll every person or business every tick. Use bounded recurrence horizons, relevant-entity activation, aggregate ambient schedules and explicit promotion of case-relevant events. Compaction must preserve meaning, versions, provenance, audit and replay sufficiency.

Before any future Neon write, measure the current database baseline; estimate incremental bytes/MiB and projected total with assumptions and uncertainty; obtain explicit user approval; then measure actual growth and compare. This document authorises no migration, seed, import or bulk write.

## 22. Failure handling and recovery

Invalid time configuration, missing owner, invalid reference, impossible interval, stale version, unavailable dependency, queue corruption, duplicate occurrence, transaction interruption or failed persistence must produce explicit diagnostics. Unsafe work is held, rejected or quarantined under declared policy; it is never silently discarded or force-executed.

Recovery restores the exact committed clock watermark, schedule versions, occurrence state and queue eligibility. Partial advancement is atomic: fully committed or rolled back. Safe halt preserves last known-good state. Recovery actions are attributable and replay-safe. If the runtime pauses after a schedule is claimed but before its owner handler is invoked, the transient claim may be returned to pending without changing due time, retry state, event watermark or domain history. If the owner handler has already been invoked, the claim is deliberately retained for BP39 owner reconciliation; it is never released speculatively because the side effect may have committed.

## 23. Observability

Expose current simulation instant, timezone/calendar version, pause state, committed watermark, queue depth, oldest due item, blocked/expired counts, retry counts, handler latency, failed execution, clock drift on external sources, recovery state and storage growth. Distinguish late, blocked, deferred, rejected, failed and committed work. Metrics and alerts do not themselves advance time.

## 24. Dependencies and interfaces

BP-35 coordinates execution and pause/resume. BP-38 validates schema and transactions. BP-39 persists clock/schedule/watermark state. BP-42 protects access. BP-43 tests deterministic chronology and failure cases. BP-44 governs calendar, timezone, recurrence, priority and precision configuration.

All domain divisions consume time services through documented contracts. Domain owners publish schedule definitions and action handlers; BP-37 does not duplicate their business rules.

## 25. Compact acceptance catalogue

The canonical formal sign-off denominator is **12 BP37 criteria**, as set by the BP17–BP44 Streamlined Acceptance Catalogue. The former 130 individual design ATs remain traceability source material and are mapped exactly once into **28 implementation subtest groups**; those groups are not additional formal criteria. No requirement is deleted or weakened.

The implementation subtest map records each group's scope, original-ID mapping and current evidence status: [BP37 Legacy AT Traceability and Implementation Subtest Map](../../implementation/BP37-COMPACT-ACCEPTANCE-CATALOGUE.md).

A formal criterion is not PASS merely because a design, adapter or partial test exists. The map distinguishes PARTIAL evidence from NOT EVIDENCED requirements. The compact single-player gameplay baseline is COMPLETE as recorded in section 28. The wider 12-criterion expanded sign-off remains PARTIAL and evidence-gated; deferred expansion work must not be confused with a blocker to the compact gameplay baseline.
## 26. Source traceability

The authoritative crosswalk maps the following requirements and tests to BP-37. Original wording remains in docs/governance/SALTWATER_MASTER_BLUEPRINT.json.

| Source ID | Source division | Incorporated intent |
|---|---|---|
| S03.R03 | Population accounting and demographic model | Temporal support for age, household, residence, occupation, eligibility, movement and life events; BP-03 retains population ownership and cap enforcement. |
| S04.R01 | Person identity and life records | Person schedules, needs, skills, employment, finances and relationship timelines reference canonical person records without duplication. |
| S05.R02 | Households, relationships and social networks | Relationship history, shared-address periods, contact patterns and plausible changes retain effective and recorded time. |
| S17.R01 | Roads, transport and mobility | Public transport timetable definitions and scheduled service runs use canonical time and versioned schedule occurrences; BP-02 owns spatial topology and BP-04 service identity. |
| S37.R02 | Arrest, search, warrants and custody | BP-37 supplies the sole canonical clock and scheduled custody-review/deadline occurrences; BP-26 owns the custody-specific elapsed-time calculation and review decisions. |
| S37.T01 | Arrest, search, warrants and custody | Custody/warrant chronology uses one canonical time basis and deterministic ordering; domain owners validate their own transitions. |
| S41.R01 | Time, calendar, schedules and simulation clock | One authoritative clock/calendar/timezone basis for shifts, opening hours, deadlines and event ordering. |
| S41.R02 | Time, calendar, schedules and simulation clock | No time advances outside the simulation; resume exactly without hidden elapsed time. |
| S41.R03 | Time, calendar, schedules and simulation clock | Support paused, active, queued and historical event states. |
| S42.R01 | Simulation engine, causality and world activity | Coordinate people, organisations, services, incidents, schedules, resources, weather and time through auditable deterministic event processing where feasible; BP-35 owns execution. |
| S42.R03 | Simulation engine, causality and world activity | Prevent impossible simultaneous states, causal loops and unexplained state mutation through owner validation and temporal invariants. |
| S42.R04 | Simulation engine, causality and world activity | Background activity does not advance while player is out. |
| S41.T01 | Time, calendar, schedules and simulation clock | All event timestamps use one canonical time basis and stable ordering. |
| S42.T01 | Simulation engine, causality and world activity | Replay of recorded event sequence yields the same authoritative state where deterministic replay is specified. |

**Traceability audit:** 11 mapped IDs checked against the current crosswalk; no extra IDs claimed.

## 27. Open configuration decisions

The following decisions remain open. The approved calendar foundation is not reopened by this list.

1. Timestamp precision and canonical ordering sequence.
2. Maximum active-time advancement per player command and simulation-step granularity.
3. Whether active simulation time advances continuously while the player is actively playing or only through explicit commands.
4. Schedule type catalogue and required fields by type.
5. Recurrence syntax, bounded expansion horizon and exception semantics.
6. Event priority classes, fairness and starvation bounds.
7. Expiry, retry, deferral and dependency-timeout policies.
8. External timestamp ingestion, clock-drift tolerance and uncertainty representation.
9. Historical correction authority and permissible correction scope.
10. Queue partitioning, idempotency-key format and replay compatibility.
11. Sensitive schedule access matrix and audit retention.
12. Operational thresholds for queue depth, lateness, retry and recovery.
13. Exact BP-43 evidence format and test harness.

**Approved temporal foundation (BP37-04, 2026-12-04):** proleptic Gregorian calendar; world tick 0 = 2026-01-01 00:00; one tick = one fictional minute (1,440 ticks/day); 24-hour civil time; fixed UTC+00:00 without daylight-saving transitions; Thursday weekday epoch; calendar `saltwater-gregorian` v1 and timezone `UTC` v1. These values are governed by [BP37-04](../../implementation/design-decisions/BP37-04-gregorian-calendar-and-utc.md).

Remaining decisions are fictional/technical configuration decisions, not permission to introduce real-world legal assumptions or advance time while paused.

## 28. Completion status

- Specification: IMPLEMENTED_COMPACT_BASELINE. Gregorian calendar, epoch, one-minute tick scale, 24-hour civil time, fixed UTC+00:00 and weekday epoch are approved; the remaining schedule/policy decisions remain open.
- Implementation: COMPLETE — compact single-player gameplay baseline. The canonical clock, approved calendar/timezone configuration, runtime projection, one-off/recurring tick scheduler, bounded retry/expiry, owner-handler delegation and safe pre-handoff pause-boundary claim release are implemented. Advanced schedule administration, exception editing, full occurrence history and post-handoff crash reconciliation remain deferred expansion work.
- Test execution: temporal configuration/checkpoint workflow [47375247745](https://github.com/Joshuaogri/saltwater/actions/runs/47375247745) passed configuration activation, checkpoint/recovery, synthetic Gregorian/UTC date reader and BP32 academy age integration. The new pause-boundary SQL acceptance passed in PKG-001 run [48351891847](https://github.com/Joshuaogri/saltwater/actions/runs/48351891847); the time-and-scheduling fast-feedback job passed in run [48352945893](https://github.com/Joshuaogri/saltwater/actions/runs/48352945893). The 12 formal criteria have not passed as a complete suite; the 28 implementation subtest groups are not a separate sign-off denominator.
- Verification: historical date-at-tick reader resolves the calendar version effective at the requested tick; synthetic Gregorian tests cover 2028 leap day and the non-leap century year 2100. The workflow used a disposable fixture and did not configure production Neon.
- Neon: The earlier compact implementation made no production write; the later production owner-chain installation is recorded above and verified in run `52339767866`.
- Current status: BP37 is COMPLETE for the compact playable scope and its owner migrations/temporal configuration are installed in production Neon. The 12-criterion expanded sign-off and deferred advanced features remain open; they are not prerequisites for compact gameplay completion.


## Implementation record — BP37-01

BP37-01 implements the existing persisted monotonic `world_tick` as the sole clock input to a first tick-based schedule registry. It does not assign tick duration or calendar semantics. The implementation adds deterministic due ordering (due tick, descending priority, stable schedule ID), one-off and interval schedules, expiry, claim tokens, attempt counts, idempotent registration, transactional claim/finalization, retryable failure, owner-domain handler dispatch and runtime lifecycle gates. Recurring schedules are re-anchored to the actual committed dispatch tick plus interval, avoiding missed-interval catch-up bursts. Domain handlers receive stable idempotency keys and must validate their own action authority.

The implementation is in `runtime/scheduling.py`; disposable SQL proposal `db/proposals/0006_bp37_tick_scheduling.sql`; tests `tests/pkg001/test_scheduling.py` and `tests/pkg001/scheduling_acceptance.sql`. Verification: [full Python and disposable PostgreSQL workflow](https://github.com/Joshuaogri/saltwater/actions/runs/45310150181) passed; [database migration validation](https://github.com/Joshuaogri/saltwater/actions/runs/45310150194) passed. Schema growth was 131,072 bytes. A 1,001-row fixture measured 466,944 bytes total heap plus indexes, approximately 466.48 bytes per schedule. Fixtures were rolled back. No production Neon schema or data was changed.

This is a bounded first implementation slice, not completion of all BP-37. Calendar and timezone configuration are now approved and integrated through BP37-04. Richer recurrence/exception/version semantics, occurrence history, cancellation policy, domain-specific schedule policies and crash reconciliation after owner handoff remain outstanding. A later additive BP37-02 increment handles only the safe pre-handoff pause boundary; claims after owner handoff are not automatically reclaimed.


## Implementation record — BP37-02 configurable temporal foundation

Added `runtime/temporal.py` with immutable, versioned configuration objects for calendar, timezone and the mapping from canonical world ticks to local civil time. Calendar definitions use an explicit repeating cycle of year/month lengths, allowing leap patterns without choosing a Saltwater calendar. Date/day-index conversion supports dates before and after the configured epoch; weekday names and epoch alignment are optional explicit configuration.

Timezone definitions retain an explicit initial offset and ordered transitions, expressed in canonical ticks rather than assumed minutes or seconds. UTC-to-local conversion is deterministic. Local-to-UTC resolution returns zero, one or multiple candidate instants so nonexistent and ambiguous civil times remain visible rather than being silently guessed. The configuration requires an explicit epoch tick and ticks-per-day. At the time this implementation increment was recorded, no Saltwater values had been selected; BP37-04 subsequently approved the Gregorian/UTC+00:00 epoch and tick scale listed in section 27.

Tests are in `tests/pkg001/test_temporal.py`. They cover calendar cycle round trips, negative years, weekday mapping, fixed offsets, day-boundary crossings, exact transition boundaries, ambiguous/nonexistent local times and invalid configuration. The tests are wired into both the Python regression and disposable PostgreSQL workflows. The isolated Python CI workflow [46206301028](https://github.com/Joshuaogri/saltwater/actions/runs/46206301028) passed compilation and all 11 foundation tests. The later runtime-integration workflow [46206793924](https://github.com/Joshuaogri/saltwater/actions/runs/46206793924) passed compilation and all 14 tests. The broad disposable PostgreSQL workflow did not reach its BP37 test step because an unrelated BP05 command-handover acceptance failed earlier in its sequence; no BP37 database changes are involved. This increment adds no SQL migration and makes no production Neon write.


## Implementation record — BP37-02 runtime clock projection

Added `RuntimeClockSnapshot` and `RuntimeTemporalClock` to `runtime/temporal.py`. The adapter reads one authoritative runtime status snapshot and projects its committed `world_tick` through the explicitly supplied `TemporalConfiguration`. It reports the local civil date/time, configured weekday, timezone offset, lifecycle/presence/active status, and calendar/timezone/configuration identifiers and versions.

The adapter is deliberately read-only: it does not advance time, persist configuration, derive elapsed time from the host clock, or override BP-35 lifecycle controls. While paused, it continues to display the exact committed tick and derived civil time; active status is false until the runtime is running and player-present. At the time this read-only projection increment was recorded, no Saltwater calendar values had been selected; BP37-04 subsequently approved the Gregorian/UTC+00:00 configuration listed in section 27.

Three runtime integration tests were added, bringing the isolated BP37 temporal suite to 14 passing tests. GitHub Actions workflow [46206793924](https://github.com/Joshuaogri/saltwater/actions/runs/46206793924) passed. Durable clock/configuration persistence and recovery remain the next implementation concern under BP37-03/BP-39. No SQL migration or production Neon write was made.


## Implementation record — BP37-03 checkpoint and configuration persistence

Inspection confirmed that BP-39 already provides the authoritative checkpoint mechanism in `db/proposals/0008_bp39_checkpoint_recovery.sql`. Its checkpoint manifest records the committed `world_tick`, `last_event_id`, event count, event-work counts and schedule counts under a repeatable-read consistency boundary. BP37-03 must extend this existing manifest rather than create a second clock watermark or duplicate checkpoint system.

The existing checkpoint manifest does not identify the active temporal configuration or preserve its content identity. `TemporalConfiguration.canonical_payload()` now produces deterministic canonical JSON, and `TemporalConfiguration.sha256` produces a content fingerprint. The runtime temporal snapshot exposes that fingerprint alongside the configuration/calendar/timezone IDs and versions. The fingerprint is a content-integrity reference; it does not replace stable configuration identity/version fields.

The isolated temporal suite now contains 15 tests and passed in [workflow 46207078552](https://github.com/Joshuaogri/saltwater/actions/runs/46207078552). BP37-03's persistence design is recorded in [`docs/implementation/design-decisions/BP37-03-temporal-configuration-persistence.md`](../../implementation/design-decisions/BP37-03-temporal-configuration-persistence.md). It specifies immutable configuration ID/version/payload/fingerprint records, a controlled and event-audited active reference, and integration with the existing BP-39 checkpoint digest, validation and recovery gates. Inspection also confirmed that temporal activation must respect the existing simulation-event lifecycle allowlist; it must not bypass the runtime state guard or invent a parallel event watermark. The existing `world_tick` and `last_event_id` remain the sole time/event watermarks. Implementation was subsequently completed in the disposable-only persistence layer and verified by the BP37-03 design decision record and workflow 46262598122. The active configuration is now loaded by the runtime reader and pinned to BP39 checkpoints. Production Neon remains untouched.


## Compact implementation boundary

BP37 is delivered as a compact playable foundation by reusing the existing canonical runtime rather than creating a second clock or scheduler:

- `runtime/kernel.py` is the only clock authority. It advances one committed tick at a time and rejects advancement unless the runtime is RUNNING and the sole player is present.
- `runtime/temporal.py` converts the committed tick through an explicitly supplied, versioned calendar/timezone configuration. It never reads the device clock and never advances time.
- `runtime/scheduling.py` provides one-off and recurring tick schedules, stable due ordering, idempotent registration, expiry, bounded retry metadata and owner-handler delegation. It does not perform the owner's domain action itself.
- Paused, stopped, recovering, safe-halted or player-absent states freeze both time advancement and due dispatch. Resuming continues from the last committed tick; there is no offline catch-up.
- The existing Simulation Director remains the NPC coordinator. Schedule execution does not independently advance time or create NPC choices.
- The approved Saltwater temporal configuration is Gregorian/UTC+00:00 with epoch 2026-01-01 00:00 and one fictional minute per tick. Runtime conversion still requires the active versioned configuration record; no host clock or device timezone is used.
- BP38 validates record/schema integrity; BP39 owns checkpoint/recovery. The temporal configuration is durably persisted and bound to BP39 checkpoints through disposable-tested proposals. No production Neon write is authorised.

The fast-feedback workflow now runs `test_temporal`, `test_scheduling` and `test_runtime_kernel` as a dedicated BP37 group. The full specification's advanced exception editing, complete occurrence history, administrative correction workflow and domain-specific policies remain deferred; they are not required for the simple player-facing clock and schedule loop.

**BP37 compact baseline status:** COMPLETE — compact single-player gameplay scope. The canonical clock, approved calendar/timezone configuration, runtime projection, one-off/recurring tick scheduler, bounded retry/expiry, owner-handler delegation and safe pre-handoff pause-boundary claim release are implemented and verified. Advanced exception editing, complete occurrence history, administrative correction, domain-specific schedule policies and post-handoff crash reconciliation remain deferred expansion work; they are not required for this compact gameplay baseline.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **12 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.


## 26. Pause-boundary claim handling (BP37-02)

A due schedule claim is a dispatch lease, not proof that its owner action ran. The scheduler now distinguishes two boundaries:

- **Before owner handoff:** if pause, absence, recovery or safe-halt is observed after claim but before invoking the owner, the matching claim token can release the row back to `pending`. The due tick, retry tick, event watermark and attempt count are restored; no fictional event is emitted.
- **After owner handoff:** if the runtime pauses after the handler has been invoked, the claim remains unresolved. BP39 owner reconciliation must determine whether the domain side effect committed. It is not automatically retried or released.

The release is token-bound and permitted in the paused runtime only for this exact state transition. A stale token cannot release another worker's claim. The disposable PostgreSQL acceptance passed in PKG-001 run `48351891847`; the pause-after-claim and pause-after-owner-handoff unit tests passed in fast-feedback run `48352945893`. No production Neon operation is authorised.

## Compact completion record

BP37 is complete within the simple playable scope. The existing kernel remains the sole clock, the existing scheduler handles bounded due work, and the existing Simulation Director remains the single NPC coordinator. No second clock, scheduler or NPC Director was created.

Verification evidence:
- Fast-feedback runtime/time/scheduling suite: [48352945893](https://github.com/Joshuaogri/saltwater/actions/runs/48352945893).
- Disposable PostgreSQL pause-boundary claim and checkpoint acceptance: [48351891847](https://github.com/Joshuaogri/saltwater/actions/runs/48351891847).
- Earlier disposable temporal configuration/checkpoint and Gregorian date-reader acceptance: [47375247745](https://github.com/Joshuaogri/saltwater/actions/runs/47375247745).

This completion does not claim the deferred advanced schedule administration or all 12 formal criteria as a fully expanded production platform. The production owner-chain installation and temporal configuration are recorded above and verified in run `52339767866`; advanced schedule administration and the expanded 12-criterion platform remain outside this compact scope.
