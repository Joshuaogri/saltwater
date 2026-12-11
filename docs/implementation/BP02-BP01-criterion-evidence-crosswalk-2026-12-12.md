# BP-02 to BP-01 criterion evidence crosswalk — 2026-12-12

**Purpose:** Map the BP-01 global criteria that are materially supported by BP-02's existing accepted geography implementation. This is a documentation crosswalk only. It does not reopen BP-02, change its denominator, or claim that BP-01 itself is verified.

## Authoritative BP-02 evidence

- BP-02 acceptance workflow [45889071983](https://github.com/Joshuaogri/saltwater/actions/runs/45889071983): successful full BP-02 acceptance, including parcel/address/access-point acceptance and evidence publication; recorded result is 37/37.
- BP-02 browser smoke [48881414295](https://github.com/Joshuaogri/saltwater/actions/runs/48881414295): successful Chromium checks for district/neighbourhood profiles, canonical location search, road-to-junction lookup, read-only text route preview, 3D-style presentation and BP-04 parcel/address hand-off. This used a disposable mocked player session; it is not proof of a live production player session.
- [BP-02 text-first completion reconciliation](BP02-text-first-completion-reconciliation-2026-12-11.md): records the accepted text-first boundary, graph facts, downstream ownership and test limitation.
- [BP-02 division specification](../blueprint/divisions/BP-02-SOVEREIGN-CITY-STATE-GEOGRAPHY.md): canonical ownership, stable spatial IDs, versioned geography, road graph, parcel/address interface and completion record.
- [44-division completion dashboard](../blueprint/BP-01-44-COMPLETION-DASHBOARD.md): records BP-02 as 37 passed, 0 partial, 0 failed, 0 unverified, 100%; BP-01's own 47 criteria remain unverified in the roll-up.

## Criterion mapping

| BP-01 criterion | Relationship to BP-02 | Existing BP-02 evidence | BP-01 roll-up treatment |
|---|---|---|---|
| A01 — one fictional sovereign city-state and one jurisdiction | Direct domain support: BP-02 defines the sole Saltwater boundary and canonical city/geography hierarchy. | BP-02 §§3–5, 18 and accepted SW-GEO-V1 release; workflow 45889071983. | Map as BP-02 supporting evidence; BP-01 criterion still requires its own cross-division reconciliation. |
| A02 — no external location becomes playable without canon amendment | Direct domain support: BP-02 distinguishes off-map references from local playable geography and disallows an off-map local road graph. | BP-02 §§3, 5 and 10; AC-A05; workflow 45889071983. | Map as BP-02 supporting evidence; no new territory or map system is implied. |
| A03 — 10,000-person cap and 9,500 opening population | Interface/dependency only. BP-02 supplies spatial/address references; BP-03 owns authoritative population membership and counting. | BP-02 ownership/dependency table and address/locality interfaces to BP-03. | Do not count BP-02 as proof of population totals or cap enforcement. |
| E01 — stable IDs persist across name/address/role changes | Direct support for geographic identities only. BP-02 defines stable spatial, area, road, node, segment, parcel and address identifiers and versioned rename/history rules. | BP-02 §§4, 9, 14 and SW-UNS-001; accepted 420 parcel IDs and 420 linked address IDs; workflow 45889071983. | Map only the geography portion; BP-01's broader person/job/role/relationship coverage remains with other owners. |
| E03 — consequential changes retain source, actor/system, time and reason | Partial/domain support: BP-02 specifies provenance, effective dates, versioned geometry and historical location resolution. | BP-02 §§14–15 and SW-UNS-001; BP-02 acceptance record. | Evidence supports geography history/provenance design; do not infer complete cross-domain event provenance from BP-02 alone. |
| E04 — original records and amendments remain distinguishable | Partial/domain support: geographic corrections, renames, closures and parcel changes preserve prior identity/history rather than silently rewriting it. | BP-02 §§14–15 and SW-UNS-001; BP-02 acceptance record. | Map geography-history evidence only; all-domain record amendment behaviour remains outside BP-02. |
| E06 — cross-domain location changes reconcile | Interface support: BP-02 is the authoritative geography provider; BP-03/BP-04/BP-08/BP-10 consume stable geography references within their own domains. | BP-02 ownership matrix; browser smoke for BP-04 parcel/address hand-off; BP-02 reconciliation note for BP-08/BP-10 ownership boundaries. | Supports location-reference contract only; does not prove all cross-domain resource/time/capacity reconciliation. |
| E08 — contradictions/invalid transitions are surfaced and blocked, not silently overwritten | Partial/domain support through stable IDs, naming collision controls, versioned correction and explicit ambiguity handling. | BP-02 §§9, 11, 14 and SW-UNS-001; disposable naming CI runs 45409845359, 45410340222 and 45411243093; full BP-02 acceptance workflow. | Map as geographic identity/ambiguity support; do not claim global contradiction handling is verified. |
| F01 — essential gameplay possible through text alone | Direct support: canonical location search, district/neighbourhood profiles, road/junction lookup and read-only text route preview. | Browser smoke 48881414295; BP-02 text-first completion reconciliation. | Map as BP-02 supporting evidence; the smoke test is a mocked player session. |
| F02 — optional visuals trace to authoritative records and cannot override them | Direct design/interface support: map visuals are views of the canonical geography; text/location records remain authoritative. | BP-02 specification and browser smoke 48881414295 (including 3D-style presentation); text-first reconciliation. | Map as BP-02 supporting evidence; no separate map authority is created. |
| F06 — every requirement maps to design, implementation, test and evidence | BP-02 has a 37/37 acceptance result and a completion reconciliation, but the current crosswalk is not a full BP-01 requirement-to-assertion matrix. | BP-02 workflow 45889071983; this crosswalk; BP-02 reconciliation note. | Supporting evidence only. BP-01's own full 47-criterion mapping remains open. |
| F07 — DESIGN, IMPLEMENTED, TESTED and VERIFIED remain distinct | BP-02's current completion record separates source implementation, test evidence, verification boundary and unperformed production Neon provisioning. | BP-02 §§19 and 21; BP-02 reconciliation note. | Supporting evidence for the BP-02 domain boundary; BP-01-wide status governance remains open. |
| F08 — no division is VERIFIED without passing tests, reconciled dependencies and reproducible evidence | BP-02 has a passing 37/37 acceptance workflow and documented downstream ownership; this does not close BP-01's own criterion catalogue. | Workflow 45889071983; browser smoke 48881414295; dashboard BP-02 row and reconciliation note. | BP-02 division evidence is retained. BP-01 overall verification remains open. |

## Explicit non-claims and ownership boundaries

- BP-02 does not own population totals, resident identity or the 10,000-person cap; those belong to BP-03 and related owners.
- BP-02 does not own property/building/premises/unit assets or occupancy; BP-04 owns those records. BP-02 supplies parcel/address/spatial locators.
- BP-02 does not own police staffing/geographic assignments or patrol behaviour; BP-08 and BP-10 consume BP-02 geography.
- BP-02's read-only route preview is not a driving simulator, live traffic service, movement-physics engine or calibrated travel-time engine.
- The Chromium smoke is not a live production-player-session test.
- The 37/37 BP-02 result does not mean BP-01's 47 criteria are all verified. The dashboard continues to show BP-01 as unreconciled.
- No production Neon schema, migration, seed, import, upload or write was performed or authorised. No Vercel deployment was performed.

## Outcome

**BP-02 remains COMPLETE / VERIFIED — 37/37 (100%).** This crosswalk records where its existing evidence supports BP-01 and where ownership remains elsewhere. It makes no implementation changes and creates no new acceptance denominator. The remaining BP-01 work is to reconcile its full 47-criterion catalogue against evidence from all owning divisions, not to rebuild BP-02.
