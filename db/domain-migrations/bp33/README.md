# BP33-owned employment and HR migrations

BP33 owns employment episodes, employment event history, leave decisions/cancellations, actual attendance and work/rest policy. BP03 owns people; BP04 owns employers/establishments; BP35 owns the shared event log; BP37 owns the canonical simulation tick; BP08 owns duty rosters.

## Current owner chain

1. `0001` — owner-clean port of the recovered historical BP33 employment foundation. The BP04 staff-role section is intentionally excluded. Employment and employment-event history are protected against row mutation and truncation; game roles receive read-only access.
2. `0002` — minimum HR leave, cancellation, actual-attendance and availability interfaces (proposal 0111).
3. `0003` — versioned work/rest policy registry (proposal 0132).
4. `0004` — controlled work/rest policy writer and append-only event history (proposal 0134).
5. `0005` — BP33-owned read-only employment/leave/attendance/work-rest contracts for BP08.

The later source proposals for opening police employment/work-rest materialisation and civilian hiring/weekly shifts remain preserved in `source-proposals/`; they are not yet part of this executable owner chain.

## Provider-owned prerequisites

- BP03 `0003`: BP03 person read/reference grant to `sw_hr_owner`.
- BP04 `0038`: BP04 business, organisation and establishment read/reference grant to `sw_hr_owner`.
- BP35 `0002`: append-only event-log privileges to `sw_hr_owner` and `sw_police_owner`.
- BP37 `0006`: canonical runtime state read/lock-column grants to `sw_hr_owner` and `sw_police_owner`.

Apply those provider migrations first, then run `scripts/migrate_bp33.py`. BP33 `0005` grants BP08 read-only access to HR projections and execute-only access to the availability reader. BP33 does not create people, employers, police personnel, career records, rosters or player bindings.

The `sw_hr_owner` role must be pre-provisioned as NOLOGIN, NOINHERIT and non-privileged. The runner is read-only by default; disposable apply requires `--apply --allow-disposable`. Production requires separate explicit authorisation, exact `neondb` targeting and a measured storage-growth ceiling.
