# BP-27 — Legal Processes

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPLETE — compact workflow plus BP38 durable legal-referral persistence  
**Automated verification:** original compact workflow passed [48552608594](https://github.com/Joshuaogri/saltwater/actions/runs/48552608594); durable PostgreSQL integration passed 16/16 in [52322985214](https://github.com/Joshuaogri/saltwater/actions/runs/52322985214); production Neon installation passed in [52323798896](https://github.com/Joshuaogri/saltwater/actions/runs/52323798896).

## Simple operating model

BP27 handles the short legal workflow between a police case and court. The player may submit a referral. NPC legal staff, controlled by the NPC Director, may authorise a charge, decline it or defer the decision. An authorised charge can be sent to BP28.

## Ownership

- BP15 owns the police case.
- BP18 owns suspect/person roles.
- BP25 owns arrest and warrant decisions.
- BP26 owns operational custody and detention.
- BP27 owns legal referrals, charge decisions and disclosure source references.
- BP28 alone owns courts, hearings, judicial rulings, verdicts and court orders.
- BP23/BP24 remain owners of exhibits and forensic reports.

## Compact workflow

1. Create a legal referral linked to an existing case, person, offence and source references.
2. Submit the referral for NPC legal review.
3. NPC legal staff record one outcome: CHARGE, NO_CHARGE or DEFER.
4. An authorised charge receives a separate charge reference.
5. Add disclosure references to exact source versions; BP27 does not copy source material.
6. File an authorised charge with BP28 using a court and filing reference.

## Rules

- A referral or charge is not a finding of guilt.
- Arrest does not automatically create a charge.
- No charge, defer and charge are distinct outcomes.
- All actions record a unique event ID, actor and monotonic in-game tick.
- Only the player or NPC Director may act; all NPC legal roles are NPC Director-controlled.
- No hidden-truth access, real-world legal identity checks, audio/video, automatic prosecution or off-screen progression.
- Text-first, lightweight and reference-only. BP27 owns a restricted BP38 canonical `legal.referral` record; BP38/BP39 provide durable append-only persistence and recovery. Source documents remain owned by BP15/BP23/BP24 and are referenced by exact ID/version only.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.


## Completion record

**Status: COMPLETE — gameplay and durable persistence implementation.** The legal referral, NPC decision, disclosure-reference and exact BP28 filing workflow is implemented. BP27's Postgres adapter stores versioned legal referrals in BP38, restores them after runtime restart, and preserves all events and exact BP28 filing references. BP27 global migration 0023 registers the restricted `legal.legal.referral` contract; BP42 migration 0018 grants player actions and field-limited canonical-record access. Full disclosure scheduling/redaction remains outside this compact scope. Production Neon installation is complete and recorded in [BP27-NEON-INSTALL-RECORD-2026-12-28](../../implementation/BP27-NEON-INSTALL-RECORD-2026-12-28.md). Global migration 0023 and BP42 migration 0018 are installed; the BP39 domain-record checkpoint includes the BP27 legal-referral group. No legal records were seeded in production.
