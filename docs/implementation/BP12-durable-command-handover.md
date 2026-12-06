# BP12 NPC incident command handover

## Simple rule

The NPC Director selects the incoming NPC commander. The outgoing NPC remains responsible until the incoming NPC acknowledges acceptance. Only then is the handover recorded as complete.

## What is recorded

One append-only BP12 record stores:
- incident reference;
- outgoing and incoming NPC commander references;
- effective game tick;
- source and authority references;
- the incoming NPC's acceptance;
- an idempotency key and the linked event.

The database rejects an unready handover, a missing acceptance, a terminal incident, conflicting replay or attempts to alter history. This is an internal fictional game mechanic; it does not represent real-world command or identity verification.

## Ownership

BP12 owns incident command handover history. BP08/BP10 remain authoritative for unit deployment and field activity. BP12 reads their current state and links their original events; it does not create duplicate deployment or field-activity records.

## Verification

The handover adapter tests and full disposable PostgreSQL PKG-001 workflow passed. Production Neon remains untouched.