# Saltwater Canon Decision Record — Scalable Primate-City Growth

**Decision ID:** SW-CANON-002  
**Date:** 2026-12-13  
**Authority:** User approval to make 9,500 the opening population rather than a lifetime ceiling, and to allow Saltwater to grow into a major primate city  
**Status:** ADOPTED; all fixed and dynamic citywide population admission ceilings prohibited by SW-CANON-003 on 2026-12-17  
**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main` only

## 1. Decision

Saltwater is designed to grow from its small opening population into a dominant national primate city and international maritime/logistics centre. **There is no fixed lifetime population ceiling.** Population growth is not subject to a citywide admission ceiling. Development and capacity inform realistic dwelling allocation and service availability, not whether a valid person may be admitted.

This decision originally superseded the permanent ceiling in SW-CANON-001. Its remaining temporary opening-phase 10,000 limit was later discontinued by SW-CANON-003 (2026-12-17). The population identity rules, opening population target, island geography and single-city scope remain unchanged.

## 2. Opening state

The opening population remains exactly:
- 9,000 civilian usual residents;
- 500 active Saltwater Police Service personnel;
- 9,500 distinct living countable people in total.

The temporary 10,000-person opening-phase/bootstrap admission ceiling in this original decision was discontinued by SW-CANON-003 on 2026-12-17. The exact 9,500 opening population remains the target, but no fixed, configurable, infrastructure-derived or dynamic citywide admission ceiling applies.

## 3. How capacity grows

Population and infrastructure capacity are separate concepts. Infrastructure, housing, utilities and public-service indicators are advisory planning inputs only; they must never create a fixed or dynamic citywide population admission ceiling. Existing blueprints may model:

- **Housing:** usable residential units and their approved occupancy capacity.
- **Utilities and public services:** water, power, sanitation, health, education, emergency response and other essential service capacity.
- **Transport and access:** road, public transport, port and passenger/freight throughput.
- **Employment and economy:** business activity, vacancies, wages and economic opportunity. Employment influences migration and city attractiveness; an individual does not need a job to qualify as a resident.
- **Land and buildings:** redevelopment, higher-density construction and conversion of suitable existing property, within the approved island geography.

No operational population admission ceiling is calculated. Infrastructure constraints may affect a specific housing allocation, service availability or gameplay outcome, but cannot reject a valid person solely because of total population. Existing people and identities are never deleted or retroactively invalidated because of capacity metrics.

Do not create a second parallel housing, business, employment, finance or infrastructure system. Reuse BP02, BP03, BP04, BP09, BP33, BP34 and their existing authoritative records.

## 4. Growth and migration

The NPC Director may simulate births, migration into Saltwater, departures, household changes and visitor/worker movements through existing BP03 lifecycle workflows. Every person remains a canonical BP03 identity and is counted using the distinct-person union rules in SW-CANON-001.

Growth should respond to believable game-world conditions, including:
- available housing and household formation;
- employment and business opportunities;
- wages, costs and economic stability;
- infrastructure and public-service quality;
- education, healthcare, safety and general city attractiveness;
- port activity, trade and international connectivity.

Do not spawn arbitrary population merely because time passes. Do not require every new resident to have a job or a home purchase; lawful residence and accommodation rules remain separate from employment.

## 5. Long-term scale and geography

The ambition is a large, nationally dominant primate city. Hundreds of thousands of residents and potentially a population approaching or exceeding one million are valid long-term possibilities, **not guaranteed targets or hard-coded milestones**.

The existing single contiguous island city-state and its approved 12 km × 9 km local map extent remain unchanged. Growth must be represented through denser development, redevelopment, vertical construction, improved transport and more capable services within that geography. No second city, detached playable territory or expansion of the map boundary is implied.

Population density and infrastructure must remain plausible for the built form. If the island's practical capacity is reached, growth should slow or change direction rather than exceed the capacity model without explanation.

## 6. Implementation constraints

- Keep the opening target and distinct-person counting formula unchanged.
- Do not introduce any fixed or dynamic citywide population admission ceiling. Housing and infrastructure metrics remain advisory and may govern only the specific resource or allocation they describe.
- Preserve atomic, concurrency-safe admission checks and idempotent lifecycle events.
- Capacity changes must be attributable, effective-dated and traceable to approved housing/infrastructure records.
- Capacity reductions must not delete, evict or silently reclassify existing people; they should constrain further admissions and trigger gameplay consequences or planned remediation.
- Do not use arbitrary hard-coded milestones such as 25,000, 100,000 or 1,000,000 as unlock conditions.
- No Neon migration, import, seed, upload or production write is authorized by this design decision.

## 7. Delivery approach

Implement in small steps:
1. Inventory the BP03 distinct-person population ledger and BP04 property/building/housing/service capacity records separately; do not convert capacity measures into a population admission limit.
2. Define one compact capacity read model that reuses those sources.
3. Add a controlled BP03 admission check against the current effective capacity while preserving atomic serialization.
4. Add simple NPC Director migration/birth/departure behaviour only where existing person lifecycle workflows support it.
5. Verify with focused tests for valid admissions above 10,000, resource-specific allocation/availability, concurrent admissions, and non-destructive infrastructure changes; no population admission cap or headroom test applies.

The design is adopted now; implementation is not to be marked complete until the corresponding runtime and database tests pass.
