# BP-29 — Corrections

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PENDING

## Simple operating model

BP29 receives a sentence issued by BP28 and records how it is carried out. It supports two simple routes: custodial admission into an NPC-run facility, or community supervision. It records completion or an authorised release. NPC correctional staff are controlled by the NPC Director.

## Ownership

- BP03 owns canonical person identity and population.
- BP26 owns police custody until accepted handover.
- BP28 owns verdicts, sentence terms and court orders.
- BP29 owns sentence execution, correctional admission, supervision and release execution.
- BP04 owns institution identity; BP29 links the facility reference.
- BP37 owns the simulation clock; BP38/BP39 own future durable persistence.

## Compact workflow

1. Receive a BP28 sentence reference. It must be linked to a GUILTY verdict.
2. For a custodial sentence, specify the receiving facility and require its NPC acknowledgement before admission becomes active.
3. For a community sentence, start a separate supervision record.
4. Record completion only with an explicit authority reference.
5. Record custodial release only with a court release-order reference.

## Rules

- BP29 never changes sentence terms or court decisions.
- A sentence received is not an admission; a transfer is not complete until acknowledged.
- Police custody remains BP26-owned until valid correctional handover.
- Release authorisation and release execution are distinct; this module records execution against the court order reference.
- No automatic progression, hidden-truth access, real-world identity checks, media or off-screen NPC activity.
- Text-first, minimal and reference-only. No Neon writes or database persistence.
- All actions carry unique event IDs, NPC/player attribution and monotonic in-game ticks.
