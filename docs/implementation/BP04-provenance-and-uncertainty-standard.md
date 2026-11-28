# BP04 provenance and uncertainty classification

**Status:** implemented on `main` for gameplay lookup records. This is a read-only presentation standard; it does not alter source archives or authoritative game records.

## Required distinctions

| Classification | Meaning | Treatment |
|---|---|---|
| `documented_source` | Explicit `evidence_class=source_documented` | A source-backed document/record; retain its source reference |
| `generated_fictional_canon` | Generated opening-world fact, identified by the dataset canon status or explicit evidence class | Valid fictional game canon, not a real-world document or observation |
| `gameplay_event` | Explicit `evidence_class=gameplay_action` | An event produced by an in-game action; retain actor, tick and source |
| `claim_or_dispute` | A record carries explicit claim/dispute fields | A claim is not automatically a verified fact; preserve its dispute state |
| `estimate` | A record contains explicit estimate fields | Preserve estimate basis/confidence; never present it as an observation |
| `observation` | A record contains explicit observation fields or a gameplay event | Preserve observation timing and source |
| `unobserved_state` | The source explicitly says `actual_state_source=not_observed` | Do not infer that the state is present, absent, open or closed |
| `derived_summary` | Counts and summaries calculated from source records | A navigation/summary aid, never a replacement for underlying records |

## Lookup behaviour

Every record returned by `BP04Lookup` carries a nested `provenance` object containing:

- origin class and assertion class;
- source dataset and collection;
- source reference and source basis when supplied;
- explicit evidence class;
- explicit uncertainty fields such as confidence, date precision, historical-date-known, claim/dispute status and observation status;
- the rule that classification uses explicit source fields and does not infer missing historical facts.

The player property and business inspection commands display origin/assertion classification, source lineage and explicit uncertainty. `source_summary()` marks collection counts as `derived_summary`.

## Preservation rules

- Missing source references remain missing; do not invent a document or source.
- `unknown`, `not_assessed`, `not_asserted`, `not_observed` and unknown historical dates remain explicit.
- Generated fictional canon is never described as a source document or real-world observation.
- Claims/disputes and estimates are not promoted to verified facts by lookup or summary.
- A summary never overwrites, merges or changes its underlying records.
- NPC and player actions are recorded by the simulation engine; the player is the only human principal.

## Ownership

BP03 owns person identity and population; BP33 owns employment; BP04 owns property/business source records and their provenance presentation; BP23 owns evidence custody; BP34 owns financial records. No duplicate person, evidence or financial records are created by this lookup layer.

No production Neon migration or write is performed by this standard.
