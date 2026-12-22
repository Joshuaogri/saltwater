# BP06/BP07 — Service-year and mandatory-retirement integration contract

**Date:** 2026-11-29  
**Branch:** `main`  
**Status:** BP37-backed projection, BP06 appointment-history reader, BP05 Chief selection/appointment, BP06/BP07 exact-boundary retirement writer and automatic retirement scheduler implemented. Full NPC retirement transaction now passes disposable PostgreSQL acceptance; structured service-credit policy and actual Saltwater calendar selection remain open. See [positive-path workflow 46268737909](https://github.com/Joshuaogri/saltwater/actions/runs/46268737909)  
**Owners:** BP06 service identity/history; BP07 service calculation/retirement; BP37 canonical time  
**Production database:** read-only; no production migration or write

## 1. Purpose

Define the authoritative source mapping and the minimum safe implementation boundary for BP07 service-year calculation and the mandatory 35-year retirement transition. This contract does not choose a Saltwater calendar, invent service credits, or settle unresolved treatment of service interruptions.

## 2. Verified source-of-truth mapping

### 2.1 Commencement

For the existing BP06 initial appointment path, the canonical commencement evidence is:

- `sw_police.personnel_service_engagement.effective_from_tick`;
- the matching append-only `personnel_service_event` row with `event_kind='appointed'` and its `effective_tick`;
- the originating appointment event and source reference.

Proposal `0024_bp06_personnel_service_records.sql` creates the initial sworn service engagement as `active` at `NEW.appointment_tick`. The engagement's `effective_from_tick` is therefore a canonical simulation tick, not a calendar date. The calendar date must be projected from that tick using the selected BP37 temporal configuration. Do not add a second, independently editable commencement date.

For a historical decision, use the effective-dated service resolver (proposal `0045_bp05_historical_command_authority_resolution.sql`) or its BP07-owned equivalent; do not infer historical service from a current-state view.

### 2.2 Calendar projection

- `sw_runtime.state.world_tick` remains the only committed simulation clock.
- BP37 `TemporalConfiguration` maps the canonical tick to a configured civil date.
- Service-year calculation must compare projected calendar dates/anniversaries. It must never divide ticks by an assumed number of ticks per year.
- The selected temporal configuration identity/version must be explicit and reproducible. BP37-03 now persists and activates versioned configurations, binds them to BP39 checkpoints and exposes a fingerprint-verified PostgreSQL runtime reader. Until an active durable configuration exists, a database-backed retirement decision must fail closed.
- Pausing or player absence freezes the committed tick; no host wall-clock time may advance service.

### 2.3 Service state and career history

BP06 owns the appointment/service engagement and append-only service events. BP07 owns career episodes, rank/post history, service-year projection and retirement. Substantive rank and acting rank are not inputs to the 35-year service-duration calculation.

The current BP06 event stream records appointment and service-state transitions. The current BP07 proposal includes a generic `service_credit_adjusted` career event kind, but does not define a structured adjustment ledger or a reproducible duration value. A generic event label is not sufficient evidence to alter retirement eligibility.

## 3. Binding rules already established

1. Mandatory retirement is on completion of 35 years of police service, not age 35.
2. It applies to every sworn officer, including the formal or acting Police Chief.
3. A Chief appointment, promotion, rank, title or command responsibility cannot extend, reset or pause the service limit.
4. The transition must occur once at the exact 35-year anniversary: not before and not after.
5. The Chief-selection 35th service-year cohort is the final service year before mandatory retirement; it is not permission to serve beyond the anniversary.
6. The BP05 service-rules addendum says ordinary leave and absence do not delay retirement. They must not be silently treated as excluded service.
7. All calculations and transitions must use effective simulation time, not wall-clock time.

## 4. Decisions still required before full calculation

The BP07 blueprint explicitly leaves the following service-credit treatment open. No calculation may guess these values:

- unpaid leave;
- suspension;
- prior service and service from a previous engagement;
- career breaks;
- re-entry and whether/how prior service is credited;
- part-time service;
- secondment.

The calendar contract also needs an explicit anniversary rule for a commencement date whose month/day does not exist in a later configured calendar year (for example, a leap-cycle boundary). Until decided, the implementation must report the case as unresolved rather than silently moving the anniversary.

Ordinary leave and absence are already covered by the binding BP05 service-rules addendum and are not to be deducted. This does not resolve suspension or the other items above.

## 5. Minimum implementation contract

The eventual BP07 service projection must:

1. Resolve one canonical sworn-service commencement tick from BP06 appointment/event history.
2. Project commencement and evaluation ticks through the same selected BP37 calendar configuration.
3. Resolve service-state/history at the requested effective tick, not merely current status.
4. Apply only explicit, authorised, append-only service-credit decisions whose units, sign, effective interval, authority and provenance are defined.
5. Calculate completed service years and the exact retirement anniversary deterministically.
6. Return a structured unresolved result when the temporal configuration, historical source evidence, anniversary rule or applicable service-credit treatment is missing.
7. Make retirement idempotent and event-backed; the effective retirement transition must update BP06 service state and BP07 career state consistently in one controlled workflow.
8. Preserve substantive rank, prior career history and the outgoing Chief's retirement; succession must not defer retirement.
9. Supply service-year cohorts to the BP05 selector from the same authoritative projection.
10. Include exact-boundary, pre-boundary, post-boundary, historical-tick, paused-clock, duplicate-event, adjustment and Chief-retirement acceptance tests.

## 6. Verified implementation status and gaps

- BP06 stores the initial appointment tick and append-only appointment event; it does not store a separate civil commencement date (which would duplicate BP37 projection).
- BP37-03 durable configuration registration/activation, checkpoint binding, recovery validation and the fingerprint-verified PostgreSQL runtime reader are implemented and passed disposable PostgreSQL acceptance.
- `runtime/bp07_service_year.py` now projects a single uninterrupted engagement through the supplied BP37 temporal configuration. It calculates completed calendar service years and the exact 35th anniversary without assuming ticks per year. It preserves the commencement local time-of-day and returns `unresolved` if the anniversary date is absent or maps to an ambiguous/nonexistent local instant.
- `PostgresServiceYearReader` now resolves the BP06 engagement and matching append-only `appointed` event for one personnel identity, uses the committed runtime tick by default, and records the active BP37 configuration identity/version alongside the result. It does not trust the mutable current engagement state as historical commencement evidence.
- BP07 has no structured service-credit adjustment ledger yet. The atomic BP06/BP07 retirement writer is implemented and its full NPC positive path now passes disposable PostgreSQL acceptance.
- `runtime/chief_selection_integration.py` now bridges verified BP07 readings into the BP05 selector. It derives cohort as completed service years plus one, excludes due-for-retirement and known non-serving candidates, and fails closed on unresolved potentially serving histories. It still receives the canonical personnel/rank/service-number snapshot and recorded interview assessments from its caller; no PostgreSQL candidate/interview adapter exists yet.
- Production Neon has no deployed BP05/BP06/BP07 police schema; all database acceptance must run on disposable PostgreSQL.

## 7. Completion gate

Do not mark BP05 service-year/retirement integration fully complete until the missing service-credit and anniversary policies are resolved, the actual Saltwater BP37 calendar is selected, the Chief selector's full authoritative database snapshot is verified, and the remaining historical/paused-clock/Chief-retirement cases pass. The core calculation, writer, scheduler and synthetic full-transaction acceptance are implemented.

**The BP37 calculator, BP06 history-reader adapter, BP05 service-year cohort bridge, authoritative interview persistence, PostgreSQL Chief-candidate adapter, exact-boundary retirement writer and automatic scheduler are implemented. Synthetic full NPC retirement transaction and Python regression pass. Structured service-credit policy, actual Saltwater calendar selection and wider historical acceptance remain incomplete. No production deployment is claimed.**


## 8. Exact-boundary BP06/BP07 retirement writer — 2026-11-29

Proposal `0053` and migration source `0059` add `sw_police.retire_career_at_tick`. The writer locks the runtime state, requires the supplied expected anniversary tick to equal the committed world tick, verifies that the active BP37 configuration ID/version still matches the calculation, and then atomically:
- transitions the primary sworn BP06 engagement to `retired` through `transition_personnel_service_engagement`;
- records a `CAREER_ENDED` simulation event and append-only BP07 `career_event`;
- ends the BP07 career episode; and
- ends BP08 unit memberships associated with the career's immutable post appointments at the retirement tick; and
- vacates every authorised post whose occupancy is ended by the immutable `career_ended` event, without rewriting post-appointment history.

The runtime adapter `PostgresMandatoryRetirementService` invokes the writer only when the BP37/BP06 reading is resolved and the current tick equals the exact 35th-anniversary tick. It refuses early, late, suspended or otherwise unresolved service histories; it does not backdate a missed boundary. Completed retirement is idempotently readable. Chief appointment records now set their authorised-post effective end to the 35th-anniversary tick minus one, preserving the exact vacancy boundary.

The BP05 disposable PostgreSQL workflow now applies proposal `0051` (BP37 active configuration), proposal `0053`, and checks the retirement function contract. The Python regression workflow covers the runtime adapter. This does not resolve BP07's open service-credit rules for unpaid leave, suspension, prior service, career breaks, re-entry, part-time service or secondment. Saltwater's actual calendar remains unselected. No production Neon migration has been deployed.


## 9. Automatic exact-tick retirement scheduling — 2026-11-29

Added `runtime/bp07_retirement_scheduler.py`:
- `PostgresRetirementScheduleRegistrar` discovers currently serving primary sworn engagements with no pending BP07 schedule, resolves the exact 35-year anniversary using the active BP37 configuration, and registers one-shot `police` schedules with `due_tick=expires_at_tick=anniversary_tick`.
- The registrar is refreshed before each coordinated tick advance, so newly appointed NPC officers are picked up. Existing pending schedules are not re-read/recreated.
- `MandatoryRetirementScheduleHandler` re-reads the service history and active calendar at dispatch. It retires only when the current committed tick equals the currently resolved anniversary. If the active calendar changed, the stale schedule is completed and replaced with a schedule for the newly resolved tick. Unsupported or unresolved service histories are not retired.
- `RetirementTickCoordinator` dispatches due schedules at the current tick before advancing, then dispatches work due at the newly committed tick before returning. A failed retirement holds the world at that exact tick and permits retry; the simulation does not advance past a failed mandatory transition.
- `PostgresPlayerApplication.advance_one_tick()` exposes this coordinated tick path. The game host must use it rather than calling `kernel.advance_tick()` directly.

The schedule uses the existing BP37 `sw_runtime.schedule` persistence and lifecycle functions; no new database migration is required. New tests cover workforce discovery, schedule idempotency, exact-tick handler execution, unresolved histories, successful coordination and same-tick retry; all passed in [Python regression run 46267541308](https://github.com/Joshuaogri/saltwater/actions/runs/46267541308). Production Neon remains untouched.


### Append-only post-occupancy retirement boundary

 The retirement writer now uses the immutable BP07 `career_ended` event as the effective end boundary for every authorised-post appointment in the retiring career. This preserves the append-only `career_post_appointment` history while making the existing occupancy-at-tick function resolve those posts as vacant at the retirement tick; the transaction then records the post-vacancy events. Officers no longer need every existing post appointment to have been pre-populated with an end tick. The disposable PostgreSQL acceptance now verifies the occupancy function honours `career_ended` and the retirement writer does not reject an officer merely because a post appointment has no pre-scheduled end tick.


**Verification:** Final verification: the Python regression passed in [run 46267858448](https://github.com/Joshuaogri/saltwater/actions/runs/46267858448), and the disposable PostgreSQL BP05/BP07 schema acceptance passed in [run 46267858475](https://github.com/Joshuaogri/saltwater/actions/runs/46267858475).


## 10. Full NPC retirement transaction acceptance — 2026-11-29

Added `tests/pkg001/bp07_retirement_positive_path_acceptance.sql` to the BP05 disposable PostgreSQL workflow. It creates a complete synthetic NPC identity and BP06 sworn engagement, opens an NPC BP07 career, creates an authorised post and BP08 unit membership, registers and activates a synthetic BP37 calendar, and advances the disposable game clock to the fixture's 35-year anniversary tick. The test executes the actual retirement writer and verifies:
- early execution is rejected without changing the active service or occupied post;
- a mismatched BP37 configuration is rejected;
- BP06 service becomes `retired` with the exact effective end tick;
- BP07 career state becomes `ended` with the matching append-only `career_ended` event;
- BP08 unit membership receives the exact `actual_end_tick`;
- the authorised post and historical occupancy reader resolve `vacant` at and after retirement;
- exactly one post-vacancy event is recorded; and
- repeating the same retirement command returns the original event without duplication, while a late/wrong-boundary command is rejected.

The first run exposed a missing fixture dependency: BP08 derives unit membership from a unit-profile row. Adding the real unit-profile dependency then exposed that retirement also needed to close the derived BP08 membership. Proposal `0053` and migration `0059` now set `unit_membership.actual_end_tick` at the same committed retirement tick. The complete disposable BP05/BP07 workflow passed in [run 46268737909](https://github.com/Joshuaogri/saltwater/actions/runs/46268737909), and the Python regression passed in [run 46268741508](https://github.com/Joshuaogri/saltwater/actions/runs/46268741508). The fixture uses only synthetic NPCs and a synthetic test calendar; it does not select or alter Saltwater canon. Production Neon remains untouched.


## 11. Police Chief retirement positive path — 2026-11-29

Extended the disposable PostgreSQL fixture to seed a second synthetic NPC as the incumbent of the canonical `SWPS-POS-CHIEF` post. The Chief's identity, BP06 service engagement, BP07 career and immutable post appointment are created at tick 0, before the synthetic world clock advances. At tick 35, the fixture calls the same `sw_police.retire_career_at_tick` writer used for every sworn officer. It verifies BP06 service is retired at the exact boundary, BP07 career is ended, and the canonical Chief post resolves vacant and has current status `vacant`. The Chief-specific positive path passed as part of [BP05 disposable PostgreSQL run 46269484012](https://github.com/Joshuaogri/saltwater/actions/runs/46269484012). An initial attempt to seed the Chief after advancing the clock correctly failed the runtime event-tick guard; the fixture was corrected to create all career and appointment history at tick 0 before advancing. This verifies that the Police Chief has no retirement exception. The calendar and all NPCs are synthetic; production Neon remains untouched.


## 10. Structured service-credit decision ledger — 2026-11-29

Proposal `0054` and migration source `0060` add `sw_police.service_credit_decision`, an append-only BP07 ledger linked to the canonical BP06 appointment and BP07 career. Each decision records its effective tick interval, explicit outcome (`credit`, `exclude`, `unresolved`, or `reverse`), optional explicitly adjudicated credited-service tick amount, policy reference/version, decision reference, authority, evidence, reason, source, committed recording tick and simulation event. The controlled writer is idempotent and executable only by `sw_game_command`; reversals are new records and never mutate the original decision.

The `service_credit_decision_current` projection excludes reversed decisions and reversal commands. `service_credit_decision_conflict` surfaces overlapping active decisions with incompatible outcomes or credited amounts instead of selecting one silently. The schema deliberately does not define the legal/policy meaning of a tick amount, apply adjustments to service-year totals, or resolve the outstanding BP07 categories (suspension, prior service, career breaks, re-entry, part-time service and secondment). Unresolved records remain unresolved. Runtime retirement and cohort calculation continue to fail closed for unsupported histories; this ledger is persistence and audit infrastructure, not a new service-credit policy.

The full NPC disposable PostgreSQL fixture now exercises an explicit credit decision, idempotent replay, a contradictory overlapping exclusion, conflict detection, reversal without mutation, and a separately recorded unresolved interval. The BP05 disposable architecture workflow applies proposal `0054` after `0053` and executes the fixture. Migration `0060` remains source-only; production Neon is untouched.


The PostgreSQL-backed service-year reader now checks the active ledger projection for decisions applying to the personnel record. It returns `unresolved` when any explicit credit/exclusion/unresolved decision exists but no approved BP07 calculation policy applies it, and separately identifies overlapping conflicts. This prevents the existing uninterrupted-service projection or retirement scheduler from silently ignoring a recorded adjudication. If the ledger migration is not present in an older schema, the reader preserves the prior behavior; the ledger table and read views remain private, with scoped SELECT on the two projections granted to `sw_game_command` only.
