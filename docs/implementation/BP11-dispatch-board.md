# BP11 Dispatch Board

**Status:** Officer dispatch board, authorised deployment creation/lifecycle, and NPC dispatch source implemented on `main`; integration acceptance in progress  
**Dependencies:** BP08 unit readiness; BP12 incident master  
**Production Neon:** unchanged

## Delivered

`runtime/bp11_dispatch_board.py` provides an officer-only dispatch board over the existing canonical records.

- `incident_queue` returns a bounded, priority-ordered queue of non-terminal BP12 incidents.
- `unit_readiness` reads the BP08 `sw_police.unit_readiness` projection and its unit capability catalogue.
- `snapshot` composes both views for a dispatcher console.

Every read requires a dedicated BP11 permission and is audited by the shared authorization service. Player principals cannot use the officer board. Database errors fail closed as service errors; no incident or unit records are mutated.

## Readiness is not assumed

BP09 now contributes verified resource readiness to `sw_police.unit_readiness.dispatch_eligible`. The officer board reads that canonical projection. The PostgreSQL NPC dispatch factory also joins the same projection and marks a unit dispatchable only when both the unit profile permits dispatch and BP09 reports `dispatch_eligible = true`. Staffing sufficiency or an available operational status alone can no longer make an NPC unit selectable.

BP11 deployment creation and lifecycle commands operate against canonical BP08 deployment records; the board remains a read model and does not create a second dispatch source of truth. The NPC dispatch factory is read-only and creates no persistent deployments.

## Tests

`tests/pkg001/test_bp11_dispatch_board.py` covers canonical incident queue reads, BP08 readiness projection, combined snapshot, zero assignment side effects, default-deny access, principal-kind separation and bounded queue limits. It is included in the PKG-001 Python workflow.

## Tests and current boundary

`tests/pkg001/test_postgres_npc_dispatch.py` now covers the canonical readiness gate: a resource-unready unit cannot be selected even when staffed and operationally available, while a resource-ready unit remains selectable. The disposable PostgreSQL integration verifies the NPC source against canonical BP05/BP08 records and ensures vacant posts do not fabricate a crew. The full disposable workflow is also exercising BP04's 20,000-name reservation acceptance before that integration step.

The NPC dispatch simulator remains a read-only simulation layer. Persistent deployment issue/acknowledgement/reassignment/completion continues through BP11/BP08's authorised command path. A verified BP10 field-activity writer/arrival interface has not yet been identified, so no BP12 arrival mirror is fabricated here. The next integration must establish that canonical field-activity source before bridging arrivals into BP12 chronology.
