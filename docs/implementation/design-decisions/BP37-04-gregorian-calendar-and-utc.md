# BP37-04 — Gregorian calendar and UTC configuration decision

**Decision date:** 2026-12-04  
**Status:** APPROVED BY USER  
**Scope:** fictional Saltwater simulation calendar; repository design and disposable acceptance only  
**Production Neon:** not authorised or changed

## Selected calendar

- Calendar: proleptic Gregorian.
- Leap-year rule: divisible by 4, except century years unless divisible by 400.
- Epoch: world tick 0 maps to 2026-01-01 00:00.
- Tick scale: 1 world tick represents one fictional minute; 1,440 ticks per day.
- Civil clock: 24-hour.
- Timezone: UTC+0, fixed offset, no daylight-saving transitions.
- Weekday epoch: 2026-01-01 is Thursday.
- Calendar identity/version: `saltwater-gregorian`, version 1.
- Timezone identity/version: `UTC`, version 1.

The calendar is represented as a 400-year repeating Gregorian month-length cycle beginning in 2026. This preserves the full Gregorian leap-year pattern without storing a separate date row for every day.

## Date-of-birth claim format

BP03 remains the sole owner of person birth-date claims. A confirmed claim uses this structured value:

```json
{
  "calendar_id": "saltwater-gregorian",
  "calendar_version": 1,
  "year": 1991,
  "month": 1,
  "day": 1
}
```

The claim retains BP03 status, confidence, effective tick, source event, actor, reason and append-only history. BP32 does not create a second date-of-birth field.

## Age calculation

BP32 resolves the admission date through `sw_runtime.world_date_at_tick(admission_tick)`, then calculates completed calendar years from the confirmed BP03 birth date. A February 29 birthday in a non-leap year reaches its next age on March 1 under the deterministic month/day comparison used by this simulation.

- Age 35 on the effective admission date: admitted.
- Age 36: rejected by the academy age limit.
- Missing, estimated, disputed, malformed, future or calendar-incompatible birth date: deferred; never guessed.

The admission assessment is append-only, idempotent, event-audited and exposes a controlled consumer gate. It does not create academy enrolment, personnel service, rank, appointment or qualification records.

## Historical correctness

BP37 resolves a date using the calendar configuration activation effective at the requested world tick. Later calendar configuration changes therefore do not rewrite an earlier admission date.

## Acceptance

Disposable PostgreSQL acceptance covers:
- Gregorian epoch and date-at-tick lookup;
- 2028 leap day and the 2100 non-leap century rule;
- confirmed birth-date claim use;
- age-35 admission and age-36 rejection;
- missing/unverified and malformed birth-date deferral;
- admission consumer denial for ineligible candidates;
- idempotent replay, immutable history and role boundaries.

No production Neon write, migration, seed or import is part of this decision.
