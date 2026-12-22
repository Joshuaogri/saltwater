# BP03 canonical person detail promotion

BP03 migration `0002_bp03_person_detail_promotion.sql` adds an append-only
promotion ledger for a canonical `sw_people.person` that becomes relevant to
an investigation.

## Authority and behaviour

- BP03 owns the canonical person identity and the FULL/BASIC detail status.
- A promotion is tied to an exact owner source reference and source version.
- The trusted BP16 specialist workflow requires BP42 investigation write access,
  BP42 source read access, and BP30 person-scoped `person_detail_promotion`
  authority before it calls the BP03 function.
- The BP16 workflow checks `sw_auth.is_player_person_bound(person_id)` first.
  A player-bound person is never promoted or treated as an NPC.
- The BP03 function checks the NPC Director actor, authority reference, exact
  canonical world tick, and canonical person existence.
- Promotion writes a BP35 simulation event and a BP03 append-only promotion row.
  The BP16 promotion link and BP15 chronology projection are written on the same
  database transaction.
- Replaying the same person/source/version returns the existing promotion.
- Multiple independently verified source versions may add promotion evidence;
  they never create a downgrade.
- The status view is FULL whenever any promotion evidence exists. There is no
  update, delete, truncate, or downgrade operation.

## Data and access

- `sw_people.person_detail_promotion` stores the source/version, actor, BP30
  authority reference, reason, effective tick, and canonical event ID.
- `sw_people.person_detail_status` exposes BASIC/FULL and evidence counts.
- `sw_people.is_person_detail_promoted(integer)` is a narrow boolean reader.
- `sw_game_command` may execute the trusted promotion function and read the
  status view; `sw_game_readonly` may read status only. Neither game role can
  read the underlying promotion ledger.

## Verification

The disposable workflow `BP03 person detail promotion disposable verification`
applies the BP03 owner migration chain, verifies replay and source provenance,
checks player-actor rejection and immutable history, then performs a read-only
checksum verification. It uses disposable PostgreSQL only. No Neon production
migration or data write is authorised by this implementation.
