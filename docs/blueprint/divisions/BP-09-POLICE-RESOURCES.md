> **Active BP-09 division specification — restored under SW-CANON-003 on 2026-12-01.** This original division remains independently active within BP01–BP44. The BP01–BP15 consolidation is historical only; any evidence produced under it must be mapped to this division's original requirements and acceptance catalogue and cannot replace them.

> **Binding population policy — SW-CANON-003 (2026-12-17):** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum. Every valid living person is counted once in BP-03's canonical ledger. Capacity indicators cannot impose a citywide population limit.


# BP-09 — Police Resources

**Project:** Saltwater, fictional sovereign city-state; one city and one jurisdiction  
**Blueprint division:** BP-09 of the fixed 44-division structure  
**Specification:** BASELINED (policy values remain governed) | **Implementation:** INCOMPLETE in current `main` | **Test:** PARTIAL (fresh-schema foundation acceptance and runtime tests pass; full lifecycle writer acceptance remains pending) | **Verification:** NOT VERIFIED against current Neon

> **Recovery update — 2026-12-25:** Historical occurrence-storage/writer sources in the archive are consolidation carryovers, not active BP09 Police Resources scope. BP12 owns incident records; BP13/BP14 own crime classification and occurrence generation. The fresh BP09 owner chain does not install them.

> **Recovery update — 2026-12-25:** The historical completed implementation sources have been restored verbatim to `db/domain-migrations/bp09/historical-source-archive/` (49 source files plus provenance manifest). Fresh-schema migration 0001 establishes the resource catalogue, requirements, assets, allocations, immutable history and inventory/readiness projections. Disposable PostgreSQL acceptance run 51839540175 and fast-feedback run 51839540124 passed. The historical full-chain replay 51838221751 also passed. This is the recovered historical package plus a proven fresh-schema foundation; the full current writer chain remains incomplete and production remains uninstalled.

> **Current-state correction — 2026-12-22:** The historical 2026-12-05 proposal inventory below is not a current implementation baseline. The corresponding `db/proposals/0155–0169` SQL files are absent from current `main`; the old asset-reservation workflow that referenced 0169 has been removed because it pointed to a retired path. Current `main` contains only the vehicle-fleet and dispatch-readiness source proposals under `db/domain-migrations/bp09/source-proposals/`, plus Python runtime and unit-test components. There is no numbered BP09 owner migration, migration runner, or owner ledger. Read-only Neon inspection found no BP09 resource catalogue, asset/allocation/readiness tables, or `sw_crime` occurrence schema. BP09 is therefore not complete and must not be marked verified on the basis of the historical proposal inventory or mocked runtime tests. See `db/domain-migrations/bp09/README.md` for the current implementation order and BP12 dependency boundary.


> **Implementation status note (2026-12-05):** Existing implementation includes the initial 15-model/527-asset catalogue, 500 unit allocations, 39 unit resource requirements, readiness projections, and an officer-scoped read service. A new controlled serialized-asset movement writer is committed as proposal `db/proposals/0155_bp09_controlled_asset_movement.sql`; it is proposal-only and has not been applied to Neon or executed against disposable PostgreSQL. Proposal `db/proposals/0156_bp09_controlled_asset_issue_return.sql` adds an auditable issue/return custody record and immutable custody-event history. Issue requires an active BP08 primary/attachment member of the asset's allocated unit, a serviceable asset physically recorded in that unit pool, BP30 issue authority and a running player-present BP37 tick. Return requires separate BP30 return authority and restores the pre-issue location; it does not itself certify the asset fit for reuse. Proposal 0156 is not applied or tested. Proposal `db/proposals/0157_bp09_inspection_and_defect_reporting.sql` adds immutable inspection records and defect reports. Failed inspections mark assets unserviceable and in maintenance; safety-critical defects do the same, while major/minor defects restrict serviceability. A passing inspection does not automatically clear quarantine or close defects. Proposal 0157 is not applied or tested. Proposal `db/proposals/0158_bp09_repair_work_orders_return_to_service.sql` adds controlled work-order opening, start and completion; linked defect resolution; and separate return-to-service acceptance. Completion leaves the asset in maintenance. Acceptance requires a passed post-repair inspection after completion, no unresolved defects, no open personnel custody and BP30 authority. Proposal 0158 is not applied or tested. Proposal `db/proposals/0159_bp09_calibration_controls.sql` adds model-level calibration requirements, immutable calibration certificates/results with provider and technician, as-found/as-left readings and tolerance checks, a BP37-tick expiry projection, and a gate preventing return-to-service acceptance when required calibration is missing, failed, out of tolerance or expired. Failed/out-of-tolerance calibration blocks serviceability; a passing calibration does not itself restore serviceability. No model calibration standards are seeded by this proposal: the standards and intervals require approved catalogue configuration. Proposal 0159 is not applied or tested. Proposal `db/proposals/0160_bp09_vehicle_fleet_operations.sql` adds a vehicle profile, immutable usage/refuel/recharge/roadworthiness history, monotonic odometer and energy-capacity controls, BP30/BP37-controlled operation recording, and a resource-readiness projection for vehicle condition, inspection, critical defects and energy reserve. The projection is deliberately not a dispatch authorisation: BP10/BP11 must still verify driver, crew, task suitability, reservation, access and operational availability. The proposal does not seed vehicle identities, fleet numbers, registrations, energy capacities or policy values. Proposal 0160 is not applied or tested. Proposal `db/proposals/0161_bp09_stock_and_consumables_control.sql` adds item/lot stock records, tick-based expiry, controlled receipt/issue/reasoned adjustment, non-negative balances, FEFO issue ordering, and a live stock/replenishment projection. It does not seed stock-item quantities or approved reorder policies. Proposal 0161 is not applied or tested. Proposal `db/proposals/0162_bp09_facility_use_and_readiness.sql` adds a police facility-use register referencing canonical BP02/BP04 property and building IDs, with occupancy/agreement, room function, access classification, custodian, permitted resource categories, operational state, controlled BP30/BP37 updates and append-only history. It does not create property/building records or assert property ownership. Proposal 0162 is not applied or tested. Proposal `db/proposals/0163_bp09_loss_recovery_writeoff_disposal.sql` adds controlled asset loss/theft/damage/recovery/write-off/disposal cases with BP30 authority, BP37 simulation-time gating, idempotency and append-only event history. Recovery returns an asset only to quarantine pending inspection; write-off and disposal cannot reactivate it. Proposal 0163 is not applied or tested. Proposal `db/proposals/0164_bp09_resource_recall_controls.sql` adds recall campaigns and traceable target actions for serialized assets and stock lots, with model/item membership checks, BP30 authority, BP37 timing, asset quarantine, stock-lot issue blocking and append-only target history. It does not silently alter stock quantities. Proposal 0164 is not applied or tested. Proposal `db/proposals/0165_bp09_recall_closure_and_disposition.sql` adds evidence-backed, BP30-authorised and BP37-timed recall campaign closure with documented outcomes and immutable closure records. Closure does not automatically release quarantined assets or recalled stock; disposition remains separately controlled. Proposal 0165 is not applied or tested. Proposal `db/proposals/0166_bp09_digital_entitlements.sql` adds a digital resource catalogue and controlled grant/suspend/reinstate/revoke lifecycle for software licences, subscriptions, data services, communication channels, managed accounts, security tokens and support contracts. It enforces capacity, subject/scope, BP30 authority, BP37-tick validity, idempotency and append-only change history; credentials and secrets are excluded. Proposal 0166 is not applied or tested. Proposal `db/proposals/0167_bp09_versioned_model_policy_catalogue.sql` adds immutable, versioned per-model operating policies for inspection and preventive-maintenance intervals, maximum service life, qualification references, permitted task scopes, restricted-use and sensitivity classification. Publication requires explicit BP30 approval and BP37 time, records provenance and effective dates, and permits only a one-time closure when superseded. It seeds no assumed standards or policy values. Proposal 0167 is not applied or tested. Proposal `db/proposals/0168_bp09_complete_recall_scope_expansion.sql` adds complete model-wide and stock-item recall expansion over every eligible serialized asset or stock lot at the snapshot tick. It records an immutable target-population count and prevents further target insertion or campaign closure until the recorded target actions exactly match that frozen population. Per-target idempotency and provenance identifiers are bounded using stable hashes. Proposal 0168 is not applied or tested. Proposal `db/proposals/0169_bp09_asset_reservation_lifecycle.sql` adds controlled, time-bounded reservations for serialized assets, with task and beneficiary references, overlap prevention, BP30-authorised release/fulfilment, append-only history and BP37-derived expiry. Active reservations block asset movement and lifecycle changes; fulfilment or release is required before issue or movement. Reservations begin at the current simulation tick, avoiding future reservations that could conflict with an intervening issue. Reservation remains distinct from allocation, issue and dispatch authorisation. Proposal 0169 is not applied or tested. Proposal `db/proposals/0170_bp09_staged_asset_receipt_acceptance.sql` adds a staged serialized-asset receipt register that consumes BP34 procurement/contract references without owning purchase orders or payment. Receipt, inspection, condition, supplier/transferor, location, ownership component, warranty/service references and discrepancies are recorded before acceptance. Open discrepancies require a separately authorised resolution record; only discrepancy-free/resolved receipts with passed or explicitly unnecessary inspection and acceptable condition can be accepted into the asset register. Acceptance creates the stable asset ID/tag, asset event and manufacturer-serial identity record; duplicate serials are rejected. Rejected or pending receipts do not create operational assets. Proposal 0170 is not applied or tested. Proposal `db/proposals/0171_bp09_receipt_inspection_evidence_gate.sql` adds immutable pre-registration inspection evidence for received assets. Acceptance is blocked unless the latest receipt inspection, ordered by authoritative simulation-event sequence, passed; a caller-supplied `inspection_outcome` value alone is insufficient. Failed, restricted or quarantined latest inspections prevent acceptance until a later passing inspection is recorded. Inspection requires BP30 authority and a running, player-present BP37 tick. Proposal 0171 is not applied or tested. Proposal `db/proposals/0172_bp09_staged_stock_receipt_acceptance.sql` adds staged bulk-stock/consumable receipts, immutable inspection records, discrepancy-resolution evidence, authorised rejection and acceptance. Pending quantities remain outside on-hand inventory; a database trigger blocks positive `received` stock events unless they correspond to a matching accepted staged receipt. Acceptance requires a passing latest inspection, acceptable condition, resolved/no discrepancy and BP30 authority, then posts the stock movement once through the existing inventory ledger. Expiry is rechecked at acceptance. Proposal 0172 is not applied or tested. Proposal `db/proposals/0180_bp09_external_asset_loan_lifecycle.sql` adds controlled external loans with agreement, borrower, scope, named external custodian, restrictions, condition, issue/return locations, due tick, BP30-authorised opening/return, append-only history and tick-derived overdue status. Ownership remains with Saltwater; the loan grants no police authority. Opening is blocked for unserviceable/issued/quarantined/permanently unavailable assets, open internal custody, and active/future reservations. Opening marks the asset issued at `EXTERNAL-LOAN:<loan_id>`, making it unavailable to ordinary internal issue/movement. Return restores the recorded actual location and allocated lifecycle only if that external-custody marker still matches; otherwise it fails rather than overwriting conflicting state. Return records actual condition for follow-up inspection/reconciliation; it does not automatically certify serviceability. Proposal 0180 is not applied or tested. Proposal `db/proposals/0181_bp09_emergency_unit_resource_diversion.sql` adds BP30-authorised, time-bounded emergency diversion of a serviceable unit-pool asset to another existing unit, while preserving the canonical home-unit allocation and ownership. It blocks assets under named custody, active reservation or external loan; records the operational need, receiving unit, expected return tick and append-only history; and derives overdue status from BP37 world time. Return restores the recorded home location only when the asset remains in the expected diversion state. Proposal 0181 is not applied or tested. These slices do not satisfy the full 58-scenario RES catalogue. Acceptance testing is deferred under the implementation-first delivery strategy; no test is represented as passed by this status note.

## 1. Purpose

Define the complete resource lifecycle supporting the Saltwater Police Service: resource categories and catalogue, acquisition, ownership/custody, inventory, allocation, assignment, reservation, issue, return, maintenance, inspection, repair, calibration, replenishment, loss, damage, write-off, disposal, retirement, facilities, vehicles, communications and computing assets, consumables, specialist equipment, resource availability, readiness, cost interfaces and audit.

BP-09 ensures that units and officers can use only resources that actually exist, are serviceable, are appropriately allocated, and are authorised for their task. It must distinguish a resource that is owned, present, allocated, issued, reserved, available, serviceable, operationally fit, accessible and authorised for use. These are not interchangeable states.

The resource model supports a detailed police simulation while keeping non-police society at the level needed to support policing. Saltwater remains one fictional sovereign city-state and one jurisdiction.

## 2. Scope and boundaries

### In scope
- Resource taxonomy, catalogue, identifiers and specifications.
- Physical and digital police assets and service resources.
- Procurement receipt, acceptance, ownership, custody and inventory.
- Locations, stores, lockers, depots, facilities and asset registers.
- Allocation to units, personnel, vehicles, facilities, incidents and tasks.
- Issue, return, transfer, reservation, loan and temporary custody.
- Availability, serviceability, readiness, compatibility and authorisation.
- Vehicle fleet, maintenance, inspection, defect and roadworthiness state.
- Equipment inspection, repair, calibration, testing and lifecycle.
- Communications devices, networks, radio equipment and operational IT assets.
- Protective and specialist equipment, evidence-processing equipment and controlled stores.
- Consumables, stock levels, expiry, replenishment and shortages.
- Facilities and physical infrastructure used by police.
- Loss, theft, damage, contamination, quarantine, write-off and disposal.
- Asset history, audit, utilisation and resource reporting.
- Resource-related cost and procurement interfaces.

### Ownership boundaries

| Concern | Owner | BP-09 responsibility |
|---|---|---|
| Police institutional structure and resource policy | BP-05/BP-30 | Consume approved mandate and policy |
| Unit membership and deployment demand | BP-08 | Allocate resources to authorised units/tasks |
| Patrol and field execution | BP-10 | Supply truthful resource state and assignments |
| Dispatch and communications workflow | BP-11 | Supply device/network capability and availability |
| Incident command and task priorities | BP-12 | Receive authorised resource requests and allocations |
| Crime scenes/evidence custody | BP-22/BP-23 | Provide equipment; never take evidential custody ownership |
| Forensic examination and calibration requirements | BP-24 | Maintain equipment/service records and calibration status |
| Custody facilities and detainee operations | BP-26 | Maintain facility/asset references; custody owns detainee process |
| Training and qualifications | BP-32 | Consume verified qualification; record equipment training assets only |
| HR and employee identity | BP-06/BP-33 | Reference personnel; no employee master data |
| Finance, procurement, budgets and payment | BP-34 | Consume approvals and costs; do not own ledger/payment |
| Geography, buildings and property | BP-02/BP-04 | Reference canonical locations/property |
| Time, shifts and simulation clock | BP-37 | Use time authority for reservations and maintenance schedules |
| Records, persistence and recovery | BP-38/BP-39 | Persist canonical asset and event records |
| Access and confidentiality | BP-42 | Enforce access and controlled-resource permissions |

BP-09 owns police resource records and their operational lifecycle. It does not own the public road network, city utilities, building ownership, employee identity, finance ledger, dispatch, incident command or evidence chain of custody.

## 3. Governing invariants

1. Every managed resource has a stable unique ID and a defined category, lifecycle state, authoritative owner/custodian and provenance.
2. A catalogue model/specification is distinct from an individual physical asset, stock lot, licence, facility, service contract or consumable quantity.
3. Ownership, custody, location, allocation, reservation, issue and operational availability are distinct relationships.
4. A resource cannot be simultaneously allocated or issued in incompatible ways unless a resource type explicitly supports shared/pooled use.
5. No unit/person may use a resource unless the resource is available, fit for purpose, within inspection/calibration/expiry, compatible, accessible and authorised for that user/task.
6. A resource's existence does not imply serviceability or readiness. Unknown/stale state is never treated as fit.
7. All movements and state changes are attributable, effective-dated, auditable and idempotent.
8. Inventory quantities cannot become negative. Serialized assets cannot be in two physical locations or assigned to two incompatible custodians at once.
9. Resource issue/return and transfer preserve custody continuity. Unresolved custody discrepancies are visible exceptions, not silently reconciled.
10. Maintenance, repair, calibration and inspection may remove an asset from availability; they cannot be bypassed by a dispatch or player command.
11. A vehicle is not dispatchable merely because it exists or is assigned to a unit; required serviceability, inspection, crew, fuel/charge and legal/operational restrictions must be met.
12. A resource request does not guarantee allocation. Shortages and conflicts must be represented truthfully.
13. Resource records never create additional living people. Police personnel are included once in the uncapped distinct-person population ledger.
14. Saltwater is one city-state and one jurisdiction. Police assets and facilities cannot establish another playable city or external policing jurisdiction.
15. No simulation time advances while the player is absent. Time-based reservations, leases, maintenance intervals, expiry and service schedules freeze with the simulation clock.
16. Historical facts are append-preserving. Corrections supersede or amend with provenance; they do not erase.
17. Player and NPC resource access follows the same compatibility, custody and authorisation rules.
18. Confidential assignments, specialist capability and protected locations are not exposed to unauthorised users.
19. No database write, procurement, migration, seed or bulk asset creation is authorised merely by this design document.
20. Fixed BP-01–BP-44 structure remains unchanged.

## 4. Resource taxonomy and catalogue

### 4.1 Catalogue model

A resource model describes a class/specification. Fields:
- resource_model_id, category_id, model_name and description;
- manufacturer/vendor reference where applicable;
- technical specification and permitted configuration;
- compatible accessories, consumables, vehicles, systems and facilities;
- intended functions and prohibited uses;
- operating conditions and environmental limits;
- inspection, maintenance, calibration and replacement requirements;
- training/qualification and user eligibility requirements;
- security/sensitivity classification;
- expected lifecycle and end-of-life criteria;
- policy/schema version and provenance.

The catalogue is versioned. A specification update does not silently change the recorded characteristics of historical assets; each asset references the applicable model/specification version.

### 4.2 Individual asset

Serialized asset fields:
- asset_id, resource_model_id and serial/registration/asset tag;
- acquisition/receipt and acceptance references;
- owner organisation and accountable custodian;
- current location and location history;
- lifecycle, serviceability and availability states;
- allocation, reservation and issue relationships;
- condition, inspection, maintenance and calibration status;
- warranty, service contract and replacement information;
- sensitivity/access class;
- acquisition cost reference (finance-owned);
- record version, provenance and audit timestamps.

Unique serial/registration values are enforced within their appropriate namespace. Where no manufacturer serial exists, an internal stable asset tag is assigned.

### 4.3 Non-serialized stock and consumables

Stock items are managed by item/model and lot/batch where relevant. Fields include stock_item_id, lot_id, location, quantity_on_hand, quantity_reserved, quantity_issued, reorder threshold, expiry date, condition, supplier/receipt reference and unit of measure.

For lot-tracked items, issue/consumption records identify the lot. For non-lot items, quantity movements remain attributable. The system must not create an individual serial record for every low-value consumable unless the resource's risk or traceability policy requires it.

### 4.4 Digital and intangible resources

Support software licences, service subscriptions, data-service entitlements, communication channels, managed accounts, cryptographic/security tokens and other non-physical resources. Track entitlement, permitted user/device, scope, seat/quantity, start/end, renewal, access state, vendor/service dependency and revocation. Do not store credentials or secrets in ordinary asset fields.

### 4.5 Resource categories

The catalogue must support, at minimum:
- vehicles and vehicle accessories;
- personal issue equipment;
- protective clothing and safety equipment;
- communications devices and infrastructure;
- computers, mobile devices, printers, storage and network assets;
- office and administrative equipment;
- patrol and traffic equipment;
- scene management and evidence-handling equipment;
- forensic and specialist examination equipment;
- custody and interview-room equipment;
- facilities, rooms, fixtures and controlled access systems;
- stores, consumables and replenishment stock;
- training equipment and simulation aids;
- software licences, data services and subscriptions;
- specialist or restricted equipment governed by dedicated authorisation;
- outsourced services, maintenance contracts and support entitlements.

Categories are extensible through BP-44 change control. A category does not itself grant operational authority.

## 5. Resource lifecycle and state model

### 5.1 Lifecycle states

A serialized asset may progress through:
- proposed/requested;
- approved for acquisition;
- ordered;
- received;
- acceptance pending;
- accepted/registered;
- in store;
- available;
- reserved;
- allocated;
- issued/in use;
- returned;
- under inspection;
- under maintenance/repair/calibration;
- quarantined;
- restricted/limited use;
- lost/stolen;
- damaged;
- written off;
- disposed/retired.

These are not necessarily one flat enum. Lifecycle, custody, serviceability, allocation and availability are orthogonal state dimensions where needed. For example, an asset can be allocated to a unit but temporarily unserviceable; a vehicle can be in maintenance and still owned by the police.

### 5.2 State transitions

Each transition requires:
- resource and current version;
- source and resulting state;
- actor and authority;
- effective simulation time;
- reason and supporting evidence/reference;
- location/custody change if relevant;
- policy and schema version;
- idempotency key.

Invalid transitions are rejected without partial side effects. A returned asset is not automatically serviceable; inspection may be required. A repaired asset is not available until the required acceptance/return-to-service check passes.

### 5.3 Availability calculation

Effective availability is derived from:
- lifecycle and serviceability;
- current location and access;
- allocation/issue/reservation conflicts;
- inspection/calibration/expiry;
- compatibility with requested task;
- user eligibility and authorisation;
- operational restrictions;
- maintenance windows and resource dependencies.

Expose both the result and reason codes: available, unavailable, reserved, allocated, issued, unserviceable, restricted, expired, missing, unknown/stale or awaiting inspection. Do not compress distinct causes into one opaque boolean.

## 6. Procurement, receipt and acceptance

BP-34 owns procurement authority, budgets, purchase orders, invoices and payment. BP-09 consumes approved procurement/contract references and manages physical/digital receipt.

Receipt workflow:
1. approved purchase/contract or authorised transfer exists;
2. supplier/donor/transferor and expected quantity/specification are identified;
3. receipt is recorded against order/transfer;
4. quantity, identity, specification and condition are checked;
5. discrepancies, damage, short shipment or substitution are recorded;
6. safety/security/technical acceptance tests are completed where required;
7. asset IDs or stock lots are created;
8. ownership, custody and storage location are established;
9. warranties, service intervals and licence terms are registered;
10. finance and procurement systems receive receipt/acceptance outcomes.

Receipt is not acceptance. A damaged or incorrect item remains quarantined or discrepancy-pending until resolved. No payment status is inferred from receipt. Donations, transfers and recovered property require a documented authority and provenance; recovered evidence/property is not automatically police operational stock.

## 7. Inventory, custody and location

### 7.1 Location model

Each resource location references canonical BP-02/BP-04 geography/property: headquarters, station, unit room, secure store, garage, vehicle, locker, field assignment or approved temporary location. A location has access classification, responsible custodian and permitted resource categories.

### 7.2 Custody

Custody is a time-bounded accountability relationship, not necessarily ownership. Custodian may be a person, unit, store, facility or contracted service. Custody transfer requires releasing and receiving acknowledgement, or a documented controlled exception. For unattended pooled resources, the accountable unit/store custodian is recorded.

### 7.3 Inventory checks

Support scheduled and event-triggered counts, reconciliation, spot checks, cycle counts and full stocktakes. Compare expected and observed quantities/identities; record variance, investigator/resolver, reason, corrective transaction and approval. A count does not silently overwrite the ledger. Discrepancies remain open until resolved.

### 7.4 Location movement

Every movement records origin, destination, dispatch/receipt time, responsible parties, reason, transport/transfer reference and condition where applicable. A resource cannot be simultaneously located at two places. Temporary field location must be recorded with a return/closure expectation.

## 8. Allocation, reservation, issue and return

### 8.1 Allocation

Allocation associates a resource with a unit, person, vehicle, facility or function for a defined period. It does not necessarily transfer custody or ownership. Allocation checks establishment, eligibility, compatibility, availability, authorisation and competing demand.

### 8.2 Reservation

Reservation holds a resource for an approved future task/time interval. It must include requester, approving authority where required, purpose, resource/quantity, time window, priority, expiry and cancellation policy. A reservation does not mean the item has been issued or physically moved.

### 8.3 Issue and return

Issue records recipient, issuer, item/quantity/serial, condition, accessories, purpose, expected return, authorisation and acknowledgement. Return records actual time, recipient/issuer, condition, quantity, missing parts, use/consumption, cleaning/decontamination, inspection requirement and discrepancy.

A personal issue item may remain assigned across shifts under an explicit continuing-custody policy. Shared equipment must be checked in/out for each custody interval. No issue may bypass user training, qualification or restricted-item approval.

### 8.4 Loans and external custody

Loans to another Saltwater agency or contractor require an agreement/reference, scope, custodian, term, access restrictions, return condition and accountability. Loans do not transfer ownership. No external entity gains police authority by holding a police asset.

## 9. Vehicles and fleet management

### 9.1 Vehicle record

Vehicle fields include vehicle_asset_id, fleet number, registration, model/specification, vehicle type, ownership/lease reference, assigned unit, home base, current location, odometer/usage measure, fuel/charge state, condition, roadworthiness/inspection state, maintenance schedule, insurance/permit references where represented in game canon, fitted equipment, communications fit, access/security class and lifecycle.

### 9.2 Vehicle states and dispatchability

Distinguish stored, available, reserved, allocated, deployed, out of service, under repair, inspection due, restricted, damaged, recovered, retired and disposed. Dispatchability requires:
- serviceable vehicle and current required inspections;
- no blocking defect or restriction;
- suitable vehicle class for task;
- available authorised driver/operator;
- required crew and equipment;
- sufficient fuel/charge for planned use under configured policy;
- permitted location/access and operational availability.

BP-10/BP-11 consume dispatchability; they do not override it.

### 9.3 Defects and maintenance

Drivers/operators can report defects with time, vehicle, symptoms, severity, safe-to-use assessment and evidence. A safety-critical defect immediately blocks use pending authorised inspection. Non-critical defects may permit restricted operation only under explicit policy. Maintenance records diagnosis, work order, parts, technician/provider, labour, completion, quality check and return-to-service approval.

### 9.4 Fleet use and lifecycle

Track allocation, keys/access, authorised operators, journey/usage records where the simulation requires them, refuelling/charging, cleaning, collision/damage, recovery, towing, modification, recall, lease expiry and disposal. Historical registrations and assigned units remain preserved. Vehicle replacement does not rewrite past patrol or incident records.

## 10. Communications, computing and information technology assets

Manage radios, base stations, dispatch consoles, telephones, mobile data terminals, body-worn cameras, computers, tablets, printers, network devices, servers, storage and approved software/service entitlements as resources.

For each device/service track:
- unique asset or entitlement ID;
- assigned user/unit/location;
- hardware/software version and configuration baseline;
- operational state and last check-in/health report;
- permitted system/network access reference;
- battery/power and accessory state where applicable;
- maintenance, update, support and end-of-life;
- security classification and incident/quarantine state.

BP-11 owns call-taking, CAD and radio operational workflows; BP-42 owns identity/access/security policy; BP-38 owns records. BP-09 must not store passwords, private keys, authentication secrets or unrestricted evidence content in asset notes.

A device reported lost, stolen, compromised or unaccounted for triggers a security incident interface, access/session revocation where authorised, preservation of relevant audit logs and physical recovery workflow. Device status does not establish the truth of any recorded content.

## 11. Facilities, stores and infrastructure

Track police-controlled or police-used facilities and spaces: stations, headquarters, substations, garages, secure stores, interview rooms, custody spaces, training rooms, laboratories and temporary operational sites. BP-02/BP-04 remain authoritative for city geography, buildings and property ownership; BP-09 stores police-use, occupancy, fit-out, access, maintenance and readiness relationships.

Facility records include:
- facility-use ID and canonical property/building reference;
- owning/occupying organisation reference;
- room/space identifier and function;
- occupancy and access classification;
- capacity and safety constraints;
- critical utilities/service dependencies;
- security/access-control asset references;
- inspection, maintenance, fault and closure status;
- responsible manager/custodian;
- operational availability and restrictions.

A facility may be owned by another entity and used by police under lease, licence or service arrangement. BP-09 records the police operational use and agreement reference, not property title. A facility closure triggers relocation/continuity decisions for affected units and resources; it does not automatically create a replacement building.

## 12. Consumables, stock and replenishment

Maintain stock by item, lot, location, quantity and unit of measure. Track reorder thresholds, lead times, supplier/contract reference, expiry, storage conditions, issue, consumption, waste, damage and returns.

Stock calculations:
- on hand = accepted receipts + approved returns + transfers in − issues/consumption − transfers out − approved write-offs;
- available = on hand − reserved − quarantined − otherwise unavailable;
- on order is reported separately and never counted as physically available.

Prevent negative stock and double reservation. Lot-controlled or expiring items use configured first-expiry/first-out or other approved issue policy. Expired, contaminated or recalled stock is quarantined and cannot be issued. Replenishment requests go to BP-34; a request does not create stock or imply supplier fulfilment.

## 13. Inspection, maintenance, calibration and repair

### 13.1 Schedules

Schedules are defined by model, asset, usage, time, condition or manufacturer/service requirement. Track due date/usage, interval, responsible role/provider, inspection checklist version, last result and next due calculation. Time-based schedules use BP-37 simulation time; usage-based schedules advance only when authoritative usage events occur.

### 13.2 Work orders

Work order fields: work_order_id, asset/facility, work type, reported defect/request, priority, authoriser, assigned technician/provider, parts/consumables, start/end, findings, work performed, test results, costs reference, outstanding defects and acceptance/return-to-service decision.

### 13.3 Calibration and specialist equipment

Where an instrument requires calibration, record calibration standard/reference, procedure version, provider/technician, as-found/as-left result, tolerance, certificate/reference, date, expiry/next due and impact of out-of-tolerance result. An expired or failed calibration blocks uses requiring valid calibration. BP-24 owns forensic method and result interpretation; BP-09 owns equipment maintenance/calibration state.

### 13.4 Quarantine and safety

Quarantine prevents issue/use pending inspection, decontamination, security review or discrepancy resolution. Only an authorised role may release quarantine with evidence and reason. Contamination, biohazard or hazardous condition is recorded as a safety state without exposing sensitive case detail unnecessarily.

## 14. Loss, theft, damage, recall and disposal

Report loss/theft/damage promptly with asset, last known custodian/location, discovery time, circumstances, severity, immediate restrictions and related incident reference. Trigger appropriate supervisory, security, finance, insurance, HR or investigative workflows. Do not assume employee culpability from a missing asset.

A damaged asset is assessed; serviceability is blocked or restricted based on risk. Recalls apply to all affected model/serial/lot instances, including those allocated or in the field. Disposal requires authority, data sanitisation where applicable, removal of access credentials, environmental/safety handling, transfer/sale/destruction record and finance update. Retired/disposed assets remain in historical records and cannot re-enter service without a formal reacquisition/inspection process.

## 15. Resource requests, prioritisation and shortage management

A request records requester, requesting unit, task/incident reference, item/capability/quantity, required time/place, priority, justification, alternatives, approval and fulfilment state. Outcomes include fulfilled, partially fulfilled, queued, substituted with approval, rejected, cancelled or unavailable.

Prioritisation follows command/incident policy (BP-05/BP-12) and procurement/resource policy (BP-30/BP-34). BP-09 reports actual stock, capability, lead time and competing commitments. It must not fabricate equipment, silently substitute a materially different item, or mark a partial request complete. Shortages may constrain deployment/readiness and must propagate to BP-08/BP-10/BP-11.

## 16. Inputs, outputs and event contracts

### Inputs
- BP-02/BP-04: canonical places, buildings, property and occupancy/agreement references.
- BP-05/BP-30: resource policy, authority and organisational structure.
- BP-06/BP-07/BP-08: personnel eligibility, unit membership, deployment and demand.
- BP-10/BP-11/BP-12: patrol, dispatch and incident requests/status.
- BP-22/BP-23/BP-24/BP-26: specialist/evidence/custody facility requirements and equipment status.
- BP-32: training/qualification outcomes.
- BP-34: approved procurement, contracts, budgets, cost and disposal transactions.
- BP-37: simulation time, usage intervals, schedules and pause.
- BP-42: permissions, security events and access revocation instructions.

### Outputs
- resource catalogue and asset/stock/entitlement register;
- custody, location, allocation, reservation, issue and movement history;
- availability/serviceability/readiness status with reason codes;
- vehicle dispatchability and fleet status;
- facility use/readiness and maintenance status;
- stock levels, shortages, expiry and replenishment demand;
- maintenance, inspection, calibration, repair and defect events;
- loss/damage/recall/disposal events;
- resource request fulfilment and constraints;
- auditable cost/procurement interfaces and operational notifications.

### Event envelope
Every event includes event ID, event type, subject ID, source, schema version, effective simulation time, recorded time, actor/authority, reason, prior/resulting version, idempotency key, provenance and visibility. Asset movements and state changes must be transactionally consistent within the owning store or use an outbox/inbox pattern across service boundaries. Replayed events cannot double-issue, double-consume or duplicate receipts.

## 17. Permissions and information boundaries

BP-42 controls access. Roles may include asset custodian, storekeeper, fleet manager, maintenance officer, procurement/finance reader, unit commander, operational supervisor, authorised user, security administrator and auditor. Permissions are scoped by resource category, location, unit, action and sensitivity.

- Read catalogue does not imply permission to view restricted asset locations.
- View allocation does not imply authority to issue or transfer.
- Issue authority does not imply procurement or disposal authority.
- A unit commander sees resources assigned to their remit, not all protected inventories.
- Dispatch receives only availability and capability needed to assign resources.
- Case teams receive task-specific resource status, not unrelated personnel or facility records.
- Restricted equipment and specialist capabilities require explicit permission.
- Secrets, credentials and sensitive network configuration are never displayed in ordinary resource views.
- All access to restricted assets, movement, exception, disposal and security incidents is audited.

## 18. Exceptions and edge cases

1. Receipt quantity differs from purchase order: record discrepancy; do not accept missing/substituted quantity silently.
2. Item arrives damaged: quarantine and record condition; no operational availability.
3. Asset has no serial number: assign stable internal tag.
4. Duplicate serial/registration: reject registration and investigate identity collision.
5. Asset exists in catalogue but no physical instance: do not treat as inventory.
6. Asset allocated to unit but not physically present: flag location/custody discrepancy.
7. Two users request same serialized asset: resolve reservation/priority; never double-issue.
8. Reservation expires: release only through simulation-time event and policy; no offline time passage.
9. Returned asset has missing accessory: record discrepancy and restrict as required.
10. Returned equipment requires cleaning/decontamination: quarantine until cleared.
11. Asset fails inspection: block or restrict use; create work order.
12. Maintenance completes without acceptance check: remain unavailable where check is required.
13. Calibration expires during an active task: flag and follow task-specific safety/evidential policy; do not represent as valid.
14. Calibration found out of tolerance: identify affected use interval and notify BP-24/other consumers for impact assessment.
15. Vehicle develops safety-critical defect: immediate dispatch block.
16. Vehicle has non-critical defect: restricted use only under explicit policy.
17. Vehicle is fuelled but crew unavailable: not dispatchable.
18. Crew available but vehicle unsuitable: not dispatchable for that task.
19. Vehicle is at another location: availability includes travel/recovery constraint; do not teleport.
20. Vehicle collision/incident: preserve pre-incident and post-incident states and trigger inspection.
21. Radio/network outage: show communications degradation and affected coverage; do not fabricate successful transmission.
22. Device lost/stolen: security workflow, access revocation and investigation interface.
23. Device compromised: quarantine and preserve logs; do not reuse pending clearance.
24. Software licence expires: access/entitlement status changes; no assumed renewal.
25. Facility is closed or unsafe: block affected uses and trigger relocation/continuity.
26. Facility owner is not police: preserve external ownership and police-use agreement.
27. Storekeeper leaves role: custody handover required; stock does not become ownerless.
28. Stocktake differs from ledger: create variance case; no direct overwrite.
29. Stock quantity would become negative: reject transaction.
30. Lot expires: quarantine affected quantity; other valid lots remain available.
31. Recall applies to some serials/lots: block affected instances only, trace all holders.
32. Replenishment order is pending: do not count as on-hand stock.
33. Partial fulfilment: record fulfilled and outstanding quantities separately.
34. Substitute resource differs materially: require approval and record specification comparison.
35. Emergency resource diversion: record authoriser, displaced commitment, risk and return/restore plan.
36. Asset loaned externally: retain ownership, custody, term and return obligations.
37. Recovered property is potential evidence: do not register as operational inventory until evidential/property owner releases it.
38. Asset lost with no known custodian: retain unresolved accountability; do not assign blame by inference.
39. Employee separates while holding equipment: trigger controlled return/recovery; preserve chain of custody.
40. Unit disbands with assigned resources: explicit reallocation/return and custody transfer.
41. Asset is written off but physically recovered: require formal reinstatement/acquisition decision; no automatic reuse.
42. Disposal of data-bearing device: require sanitisation/destruction evidence and access revocation.
43. Asset record correction: preserve original event and correction provenance.
44. Duplicate receipt or transfer event: idempotency prevents duplicate quantity.
45. Out-of-order movement events: reconcile by authoritative sequence; never place asset in two locations.
46. Time paused: no maintenance interval, reservation, expiry or service schedule advances.
47. Usage-based maintenance without verified usage: do not estimate or fabricate usage.
48. Unauthorised person requests restricted equipment: deny and audit without disclosing unnecessary detail.
49. Readiness data is stale: display unknown/stale, not ready.
50. Resource category is retired: preserve existing records; prevent new issue unless grandfathered policy permits.
51. A unit requests resources beyond establishment/budget: route approval; no automatic procurement.
52. An item is shared pool equipment: record pool custodian and individual checkout intervals.
53. A resource is simultaneously reserved and deployed: reject conflicting state unless explicit task policy permits pre-emption.
54. An accessory is incompatible: block the combined configuration.
55. An asset is under warranty: route eligible repair through warranty contract reference.
56. A service provider misses maintenance deadline: mark overdue and adjust readiness; record contract escalation.
57. A facility's critical utility fails: degrade or close affected function, not necessarily entire facility.
58. A temporary facility is created for an operation: require location, authority, capacity, security, expiry and closure.
59. A recalled model is in a closed unit store: still trace and quarantine; storage does not exempt it.
60. A resource is accessible but not authorised: deny use; physical access is not permission.
61. A person is qualified but not assigned/authorised: no resource privilege by qualification alone.
62. A resource is assigned but user is no longer eligible: block use and trigger return/reassignment.
63. A resource is needed for a protected case: restrict assignment metadata and location to authorised roles.
64. Population exceeds the former 10,000 threshold: resource processes may still admit valid people through BP-03; vendors/technicians must use canonical person identities and be counted once.
65. External location appears on a vendor/service record: store as external supplier context only; do not create another playable territory.
66. A device's clock differs from simulation time: preserve raw device timestamp separately and reconcile under BP-37; never rewrite authoritative simulation time.
67. A work order is cancelled after parts are consumed: retain consumption and cancellation reason.
68. A vehicle is sold/transferred: close police custody and access, preserve finance and historical use references.
69. Resource request is denied: preserve reason and allow configured resubmission/appeal; do not fabricate fulfilment.
70. A maintenance action affects evidence integrity: isolate equipment and notify BP-23/BP-24 for assessment.
71. A unit commander attempts self-approved disposal: enforce separation of duties if policy requires.
72. Resource is physically destroyed but record still active: reconcile via loss/damage event and authorised write-off.
73. A temporary loan is not returned: overdue status and escalation; do not silently extend.
74. A facility access-control system fails: apply safe fallback/closure procedure; do not assume doors/security work.
75. A resource's owner and custodian differ: preserve both roles and approval paths.
76. A resource is shared by multiple units: define primary custodian, reservation priority and conflict rules.
77. A critical resource is unavailable during an incident: report constraint to command/dispatch; no automatic fictional substitute.
78. Resource allocation would exceed total person cap via an NPC supplier/technician creation: block person creation at population owner; resources can exist without inventing personnel.
79. A resource's model specification changes: historical asset retains old version unless formally upgraded.
80. A retired asset is referenced by a historical incident: reference remains valid and readable under permissions.

## 19. Cross-system effects

- BP-02/BP-04 supply canonical geography, property and facility ownership references.
- BP-05/BP-08 supply unit structure, authority, membership, deployment demand and accountability.
- BP-10/BP-11 consume patrol, fleet, communications and availability status.
- BP-12 supplies incident priority and resource tasking.
- BP-22/BP-23/BP-24/BP-26 use specialist equipment/facilities while retaining their own scene, evidence, forensic and custody ownership.
- BP-30 governs resource policy; BP-32 supplies user qualification/training; BP-34 owns procurement, contracts, costs and finance.
- BP-37 controls all simulation-time schedules and pause behaviour.
- BP-38/BP-39 persist canonical records and recovery state.
- BP-40/BP-41 present resource views and notifications through authorised interfaces.
- BP-42 enforces access and security controls; BP-43 tests lifecycle and consistency; BP-44 controls catalogue/policy changes.

## 20. Acceptance tests and evidence

Each test records fixture IDs, model/policy version, source events, expected/actual state, simulation timestamps and reproducible evidence. All fixtures are fictional.

| ID | Scenario | Required result |
|---|---|---|
| RES-001 | Register catalogue model | Versioned model created; no physical stock implied |
| RES-002 | Register serialized asset | Stable ID and unique tag/serial |
| RES-003 | Duplicate serial | Reject |
| RES-004 | Receive correct purchase quantity | Receipt linked to procurement; acceptance separate |
| RES-005 | Receive damaged/substituted item | Quarantine/discrepancy; no available stock |
| RES-006 | Accept item | Asset/stock created with owner, custodian and location |
| RES-007 | Move asset | Origin/destination and custody history recorded |
| RES-008 | Attempt conflicting location | Reject or reconcile; never two locations |
| RES-009 | Allocate asset to unit | Eligibility/capacity and authority validated |
| RES-010 | Reserve asset | Time-bounded hold distinct from issue |
| RES-011 | Duplicate issue event | Apply once |
| RES-012 | Issue restricted item to unauthorised user | Deny and audit |
| RES-013 | Return item with damage | Restrict/quarantine and create follow-up |
| RES-014 | Transfer custody | Releasing/receiving acknowledgement or exception |
| RES-015 | Inventory count variance | Variance record; ledger not silently overwritten |
| RES-016 | Stock consumption exceeds available quantity | Reject negative balance |
| RES-017 | Expired lot | Quarantine lot; valid lots unaffected |
| RES-018 | Pending purchase order | Not counted as on-hand |
| RES-019 | Partial fulfilment | Outstanding quantity remains visible |
| RES-020 | Vehicle without current inspection | Not dispatchable |
| RES-021 | Vehicle with safety-critical defect | Dispatch blocked |
| RES-022 | Vehicle without eligible crew | Not dispatchable |
| RES-023 | Vehicle lacks required task compatibility | Reject task allocation |
| RES-024 | Vehicle fuel/charge insufficient | Not dispatchable under configured threshold |
| RES-025 | Maintenance completed without acceptance | Remains unavailable |
| RES-026 | Calibration expires | Uses requiring valid calibration blocked |
| RES-027 | Out-of-tolerance calibration | Impact notification and traceable interval |
| RES-028 | Lost device | Security workflow and authorised access revocation |
| RES-029 | Compromised device | Quarantine and log preservation |
| RES-030 | Software entitlement expires | Entitlement/access status updated |
| RES-031 | Facility closes | Affected functions blocked; continuity task created |
| RES-032 | External-owned facility used by police | Ownership remains external; police-use agreement referenced |
| RES-033 | Asset recall | All affected serials/lots identified and quarantined |
| RES-034 | Asset disposal | Approval, sanitisation and disposition evidence |
| RES-035 | Recovered evidence offered as inventory | Reject until evidence/property owner releases it |
| RES-036 | Unit disbands | Resources explicitly reassigned/returned |
| RES-037 | Employee separates with issued asset | Recovery workflow; history retained |
| RES-038 | Time paused | No expiry, reservation or maintenance time advances |
| RES-039 | Stale readiness inputs | Status unknown/stale, never ready |
| RES-040 | Duplicate stock receipt | Idempotency prevents duplicate quantity |
| RES-041 | Out-of-order movement events | Deterministic reconciliation |
| RES-042 | Resource request exceeds available stock | Partial/queued/denied outcome; no fabricated stock |
| RES-043 | Substitute resource requested | Material substitution requires approval |
| RES-044 | Emergency diversion | Authoriser and displaced commitment recorded |
| RES-045 | External loan overdue | Overdue and escalation; ownership retained |
| RES-046 | Model specification updated | Historical asset version preserved |
| RES-047 | Asset assigned to unqualified user | Use blocked |
| RES-048 | Qualified but unauthorised user | Use blocked |
| RES-049 | Resource shared across units | Custodian and reservation conflict rules enforced |
| RES-050 | Rebuild asset/stock projections | Deterministic results from canonical events |
| RES-051 | Resource record accessed without permission | Denied and audited |
| RES-052 | Write-off asset later recovered | No automatic reactivation |
| RES-053 | Work order cancelled after consumption | Consumed parts and cancellation retained |
| RES-054 | Resource request denied | Reason and resubmission path retained |
| RES-055 | Facility critical utility failure | Affected readiness accurately degraded |
| RES-056 | Historical incident references disposed asset | Reference remains resolvable |
| RES-057 | Resource operation creates or references a person | BP-03 validates identity and counts the person once; no population ceiling applies |
| RES-058 | Resource process runs while simulation paused | No time-dependent state advances |

## 21. Non-functional and operational requirements

- **Integrity:** unique asset identity, non-negative stock, valid custody, valid locations and compatible lifecycle transitions.
- **Temporal correctness:** simulation time only; pause freezes time-based obligations.
- **Traceability:** acquisition-to-disposal lifecycle and custody chain are reconstructable.
- **Availability truthfulness:** missing/stale/failed checks never imply ready.
- **Idempotency:** duplicate receipt, issue, consumption, transfer or maintenance events apply once.
- **Security:** access is scoped; secrets are excluded; restricted assets are protected.
- **Operational resilience:** loss of a resource record projection can be rebuilt from canonical events.
- **Efficiency:** catalogue models are shared; individual assets are created only when warranted; stock is quantity/lot based; avoid duplicating finance, property, personnel and evidence data.
- **Explainability:** report why a resource is unavailable and which dependency blocks it.
- **Audit:** privileged actions, exceptions, discrepancies, overrides and disposals are recorded.
- **Interoperability:** downstream units/dispatch receive stable IDs and versioned minimal events.
- **Simulation realism:** resources are finite, location-bound and subject to maintenance, replenishment and competing demand.

## 22. Source traceability

Exact source obligations: S22.R01 (police resource capability interface for emergency response/mutual aid only); S22.R02 (police-owned equipment/resource availability); S22.T01 (police resource readiness contribution to cross-agency reconciliation). BP-09 does not own non-police agency equipment, employment or unit records.

Primary source divisions: S16 utilities/energy/communications infrastructure; S17 roads/transport/mobility; S18 buildings/facilities/physical assets; S22 emergency services/civil protection (coordination only); S23 police service governance/structure; S25 duty rosters/staffing/deployment; S27 911/CAD/dispatch; S28 patrol/response/field operations; S30 case/investigative command; S32 evidence/scene resources (BP-22/BP-23 ownership); S33 forensic specialist equipment (BP-24 method ownership); S37 arrest/search/warrants/custody (BP-25/BP-26 process ownership); S46 database/persistence; S47 storage/capacity governance (records/storage architecture interface); S48 security/permissions; S49 backup/recovery; S50 testing; S51 observability/maintenance; S52 canon/change control. All requirement/test IDs and source JSON pointers must be semantically checked against the 52→44 crosswalk before approval.

## 23. Open decisions

1. Exact resource categories, catalogue naming and controlled vocabularies.
2. Which assets are serialized, lot-tracked or quantity-only.
3. Police facilities and their property/occupancy agreements.
4. Fleet size, vehicle types, base locations, replacement policy and assignment ratios.
5. Vehicle inspection, defect severity, dispatchability and fuel/charge thresholds.
6. Personal issue versus pooled equipment policy and custody intervals.
7. Restricted-resource categories, authorisation levels and approval separation.
8. Maintenance intervals, inspection checklists, calibration standards and return-to-service authorities.
9. Consumable reorder thresholds, suppliers, lead times, expiry and stock rotation rules.
10. Emergency allocation priority and resource-conflict arbitration.
11. Digital entitlement/licence model and service provider dependencies.
12. Facility readiness formula and critical utility dependencies.
13. Procurement and disposal approval thresholds (BP-34).
14. Which resource movements require dual acknowledgement or independent witness.
15. Retention periods for usage telemetry and device-health events (BP-38/BP-44).
16. Exact resource readiness metrics and data freshness thresholds.
17. Treatment of leased, donated, recovered and externally loaned assets.
18. Which specialist assets/locations require concealed existence as well as concealed detail.

Do not invent permanent quantities, supplier contracts, fleet numbers, unit budgets or facility addresses while these decisions remain open. The architecture and invariants above remain the binding draft.

## 23A. Staged stock receipt implementation note

Proposal 0172 adds pending stock-delivery records, immutable inspection and discrepancy evidence, rejection, and controlled acceptance that posts exactly one receipt through the existing stock movement ledger. A stock-event guard rejects positive receipt movements without a matching accepted staged receipt. Inspection events use `POLICE_STOCK_RECEIPT_INSPECTED`; discrepancy resolutions use `POLICE_STOCK_RECEIPT_DISCREPANCY_RESOLVED` (corrected in the proposal before application). This remains proposal-only and untested; no stock catalogue, supplier, quantity, expiry or procurement values are seeded.

## 23B. Stock request and fulfilment implementation note

Proposal 0173 adds one-item stock requests, BP30-authorised reservations against existing lots, FEFO allocation, partial reservation and issue, explicit queued status, release of unused commitments, and a request-status projection showing requested, reserved, issued and outstanding quantities. Reservations are commitments, not physical stock movements. A stock-event guard prevents ordinary issues from consuming quantities committed to other requests; request fulfilment releases its committed slice transactionally before using the existing stock movement writer. It creates no stock catalogue entries or assumed demand. Proposal-only and untested.


## 23C. Stock request decision lifecycle implementation note

Proposal 0174 adds a BP30-authorised denial/cancellation operation for stock requests. Denial is blocked once any quantity has been issued; cancellation may preserve partial issue history while releasing all unissued lot commitments. Both outcomes are recorded in the simulation event and append-only request-event history, and neither changes physical on-hand stock. Proposal-only and untested; authority action identifiers and schema integration remain for deferred validation.

## 24. Completion criteria

BP-09 may move to DESIGNED only after semantic reconciliation of every mapped source requirement and test; explicit resolution or acceptance of open policy decisions; contract reconciliation with BP-02/BP-04/BP-05/BP-06/BP-07/BP-08/BP-10/BP-11/BP-12/BP-22/BP-23/BP-24/BP-26/BP-30/BP-32/BP-34/BP-37/BP-38/BP-39/BP-42; and user review/approval.

Implementation, testing and verification remain separate states. This specification authorises no Neon schema change, migration, seed, import, procurement transaction or database write.


## 23D. Stocktake count and variance reconciliation implementation note

Proposal 0179 adds a controlled stocktake workflow for existing stock lots. A count is an immutable observation containing the book balance, physical count, location, simulation tick, counter, authority and provenance. The count does not alter on-hand inventory. A separate BP30-authorised reconciliation records a zero-variance closure or routes a non-zero variance through the existing `record_stock_movement` adjustment path. Reconciliation is rejected if the lot balance or location changed after the count, requiring a fresh count rather than applying stale variance. The reconciliation command is replay-safe and the count remains auditable. Proposal-only; not applied to Neon and not tested.



## 23E. External asset loan lifecycle implementation note

Proposal 0180 creates a distinct external-custody relationship without transferring ownership or changing the asset's canonical location/lifecycle as if it were an internal movement. It records the agreement, borrower organisation, loan purpose/scope, external custodian, access restrictions, issue condition, expected return location and simulation-tick due date. Opening and return require separate BP30 decisions under a running, player-present BP37 clock. The asset cannot be loaned while it is issued internally, already under external loan, reserved, unserviceable, quarantined or permanently unavailable. Overdue status is derived from world tick and therefore freezes when simulation time is paused. Return records actual location and condition; any discrepancy remains visible for subsequent inspection/reconciliation. Proposal-only; not applied to Neon or tested.



Proposal `db/proposals/0182_bp09_external_loan_escalation_return_disposition.sql` adds BP30-authorised due/overdue/senior-review escalation records without mutating the underlying loan or pretending to send external notices. It also routes returned assets through the existing BP09 post-incident inspection writer and records the resulting disposition; failed/restricted/quarantined outcomes remain unavailable for ordinary use, and a passing inspection is evidence rather than automatic return-to-service. Proposal 0182 depends on 0157 and 0180, is proposal-only, and has not been applied to Neon or tested.

Proposal `db/proposals/0183_bp09_digital_entitlement_consumption_integration.sql` adds a shared exact-match entitlement predicate for consuming systems and a tick-aware capacity projection. Consumers must supply resource code, subject kind/reference, scope and simulation tick; there is no wildcard inheritance. A positive result only confirms the entitlement record is effective—it does not replace authentication, device security, BP30 authority or operational task approval. Proposal 0183 depends on 0166, remains proposal-only and has not been applied to Neon or tested.

Receipt-to-stock reconciliation is already implemented in proposal `db/proposals/0172_bp09_staged_stock_receipt_acceptance.sql`; no duplicate proposal was created. Accepted staged receipts post exactly once through `record_stock_movement` in proposal 0161, and a stock-event trigger requires a matching accepted receipt, item, quantity, lot, location, expiry and canonical simulation event. The receipt retains the resulting stock movement event reference. This remains proposal-only and requires deferred integration testing, including transaction rollback, replay, trigger ordering, and consistency of the acceptance-event versus stock-movement-event references.

Proposal `db/proposals/0184_bp09_stock_request_substitute_approval.sql` adds a BP30-authorised, append-only approval for one substitute stock item on an existing single-item request line. It preserves the originally requested item in the approval record, changes the line to the approved substitute only before any reservation or issue, and allows the existing BP09 reservation/issue writers to fulfil that approved item without duplicating inventory movement logic. A second substitute cannot be approved on the same line. Proposal-only; not applied to Neon or tested. Deferred tests must validate trigger ordering/privileges, idempotent replay, authority scope, no post-reservation substitution, and correct FEFO/commitment/issue behaviour for the substitute item.

### BP09 → BP11 fleet-readiness interface
Proposal `db/proposals/0185_bp11_bp09_vehicle_dispatch_readiness_gate.sql` adds a guard to the existing BP11 deployment-vehicle reservation table. Before a reservation is inserted, it requires the canonical BP09 `vehicle_dispatch_readiness` projection to return `resource_eligible`; missing fleet profiles, inspection due, safety-critical defects, restricted/unroadworthy status, inadequate energy or other unavailable states block the reservation. BP09 remains the sole owner of fleet readiness policy; BP11 retains deployment authority and lifecycle. The guard is a reservation-time projection check and deliberately takes no additional row locks: BP09 vehicle writers lock vehicle_profile before resource_asset, while the existing BP11 assignment writer holds resource_asset first. This avoids a lock-order inversion; operational dispatch must re-evaluate readiness if condition may have changed after reservation. Proposal-only; not applied to Neon or tested. Deferred integration checks must validate proposal ordering (0160 before 0185), trigger privileges, lock interactions with inspection/defect/energy writers, current-tick readiness semantics for future-dated deployments, and assignment/replay behaviour.

### BP10 mobile-patrol readiness consumer
BP10 consumes the canonical BP09 `vehicle_dispatch_readiness` projection at the mobile-patrol start and arrival boundaries. It does not duplicate fleet policy. Only `mobile_patrol` requires a deployment-reserved, currently `resource_eligible` vehicle; `foot_patrol` and other activity types are not globally vehicle-gated. The check is a command-time readiness snapshot, not a future-state forecast. Proposal 0186 is proposal-only, unapplied to Neon and untested; acceptance is deferred. Operational dispatch and readiness changes after arrival remain part of the later BP10/BP11 integration work.


### BP09 → BP11 dispatch-time readiness revalidation
Proposal `db/proposals/0187_bp11_dispatch_time_vehicle_readiness.sql` reuses the canonical `vehicle_dispatch_readiness` projection at BP11's operational `mobilising` and `started` deployment-event boundaries. When a deployment has reserved vehicles, at least one must remain assigned and currently `resource_eligible`; if all reserved vehicles have become unavailable since reservation, dispatch progression is blocked. Deployments with no reserved vehicle remain eligible for foot/non-vehicle response, while BP10 proposal 0186 separately enforces a vehicle for mobile-patrol activity. The guard adds no duplicate fleet policy and takes no extra row locks. Proposal-only; not applied to Neon or tested. Deferred integration testing must validate event trigger order, readiness-view cardinality, released-resource timing, privileges, concurrency and dispatch transition chronology.


## 23F. BP09 completion work — 2026-12-06

The implementation-first work now includes the controlled resource lifecycle proposal chain 0155–0174 and 0179–0188, plus BP10/BP11 vehicle-readiness integration proposals 0185–0187. Proposal 0188 replaces the original closed seven-category CHECK with a BP44-governed resource-category registry while preserving the existing seven category codes and all current model rows. Proposal 0183 now rejects an entitlement check unless the supplied tick equals the trusted BP37 world tick while the simulation is running and the player is present. Proposal 0170 reuses the original append-only history guard from 0027 rather than redeclaring it. The disposable migration order now applies BP10 field-activity schema before the mobile-patrol readiness trigger, and the BP11 vehicle-readiness SQL comment has been corrected.

A consolidated disposable PostgreSQL schema acceptance file, `tests/pkg001/bp09_resource_lifecycle_acceptance.sql`, checks the BP09 lifecycle tables, views, writer functions, category registry and canonical vehicle-readiness projection. Source-contract tests are in `tests/pkg001/test_bp09_lifecycle_chain_contract.py`. These checks are included in the disposable/fast-feedback workflows.

**Verification is not yet passed.** Disposable run 1772 exposed the duplicate helper declaration; run 1783 exposed duplicate provenance uniqueness in the new category registry; run 1785 confirmed that correction and exposed an unescaped apostrophe in proposal 0185. The helper, provenance constraint and SQL quoting have been corrected. Subsequent attempts were cancelled by newer pushes before completing. No BP09 lifecycle acceptance result is claimed, and no production Neon schema or data has been changed. BP09 remains PARTIAL until the corrected disposable PostgreSQL chain and the consolidated acceptance checks complete successfully, followed by resolution of any remaining behavioural gaps.


## 23G. BP09 completion verdict — 2026-12-06

BP09-owned resource lifecycle implementation is complete in the repository. The validated chain includes proposals 0155–0174, 0179–0184, 0188 and 0189; the BP10/BP11 vehicle-readiness integration proposals 0185–0187; and additive migration 0098, which provides a typed text `subject_ref` for non-person event subjects while preserving integer `subject_id` for person events.

The final closure work adds controlled work-order cancellation that preserves consumed-stock history and leaves the asset unavailable pending separate acceptance, plus evidence-backed data sanitisation and BP42 access-revocation references required before disposal of data-bearing assets. The extensible category catalogue preserves all original categories. Digital entitlement checks use the trusted current BP37 tick and require the simulation to be running and player-present.

**Verification evidence**
- Disposable PostgreSQL workflow run `47589673737`: **69 steps passed, 0 failed**.
- Fast-feedback workflow run `47589673755`: **all 6 jobs passed**, including compilation and the BP09 resource regression group.
- The disposable run passed the BP09 resource inventory/readiness acceptance, the consolidated BP09 lifecycle schema acceptance, and the BP11 vehicle reservation/readiness integration acceptance.
- The consolidated gate keeps the original RES-001–058 scenario catalogue as traceability; it does not create 58 duplicated one-off tests. Focused tests cover the BP09 service, lifecycle SQL contracts, substitute approval, event-subject integrity, and the connected BP11 vehicle gate.

Cross-blueprint controls remain with their owning divisions rather than being duplicated in BP09: personnel separation and unit disbandment (BP06/BP08), qualification (BP32), procurement/budget/contracts (BP34), time/pause (BP37), evidence and forensic release (BP23/BP24), property/utility records (BP02/BP04), and permissions/security/access revocation (BP42). BP09 records the relevant resource state and references at those boundaries.

**Release boundary:** no production Neon migration or data import was performed. BP09 is implementation-complete and disposable-validated in GitHub; production installation remains a separate release operation requiring the migration package size in MB and the user's production-write approval.


## 23H. Current repository source-availability clarification — 2026-12-19

The historical completion verdict in §23G and its 2026-12-08 disposable run evidence are retained. A fresh recursive inspection of current GitHub `main`, however, finds no `db/proposals/` directory. The current workflow and source-contract tests still reference the historical BP09 proposal chain, but the proposal SQL definitions are not present in the current tree. Surviving materials include this BP09 specification, the runtime resource-readiness reader, lifecycle/reservation acceptance SQL, and source-contract tests.

This is a source-availability and future fresh-database implementation issue, not a retroactive invalidation of the historical run and not a reopening of BP09's accepted implementation boundary. The historical proposal files must not be restored as the new schema baseline. The new 0001-based database architecture must specify BP09 writers afresh from this original specification, surviving acceptance assertions, runtime interfaces and cross-blueprint contracts. Exact signatures, PostgreSQL types, lock ordering, transaction boundaries and grants remain unverified until that fresh design is completed.

No production Neon migration or data import is authorised by this clarification.


### Fresh writer design reference — 2026-12-19

The source-derived fresh writer inventory is documented in `docs/database/SALTWATER-BP09-FRESH-WRITER-SPECIFICATION-V1.md`. It is a design draft only. Historical proposal SQL remains absent and must not be restored; exact signatures, PostgreSQL types, transaction/locking rules and authorization contracts remain open before fresh DDL. This note does not change BP09's recorded completion boundary or authorize production writes.


### BP30/BP42/BP37 fresh writer contract reference — 2026-12-19

The source-derived fresh writer design now includes proposed per-operation BP42 action IDs/resource scopes, BP30 authority action/scope categories, verified-principal binding and BP37 current-tick/pause invariants. These are design proposals only: they are not active grants, BP30 decisions or implemented writer integrations. The officer reader's existing authorization path is not treated as proof of write authorization. See `docs/database/SALTWATER-BP09-FRESH-WRITER-SPECIFICATION-V1.md` §§9–10. No BP09 completion status or production database state is changed.


## 23I. Fresh-schema reconstruction and Neon production installation — 2026-12-25

This section supersedes the future-work and production-not-installed statements in the earlier dated status notes above. Those notes remain as historical records of the state at the time they were written.

The fresh-schema BP09 implementation has been recreated as 24 contiguous owner migrations (0001–0024). It ports the current resource lifecycle into the new schema rather than replaying the archived historical proposal SQL. The BP08-owned unit_resource_readiness attestation table remains intact; BP09 publishes its computed readiness separately through unit_resource_readiness_projection.

**Disposable acceptance:** GitHub Actions run 51852245939 passed the full BP09 fresh-schema owner validation. Fast-feedback run 51852245886 passed all 43 jobs, including BP09. The pinned historical replay remains separately recorded as run 51838221751.

**Neon production installation:** after the user's explicit authorization, BP30 migration 0005, BP37 migration 0021 and BP42 migration 0009 were installed first, followed by BP09 migrations 0001–0024, on project misty-breeze-20463094 / production branch br-still-cloud-bdvaw8u4 / database neondb. The four ledgers are contiguous at BP30=5, BP37=21, BP42=9 and BP09=24. All 24 BP09 SHA-256 checksums match current main source. Read-only verification found all 78 expected BP09 tables/views, all 62 expected writer functions, and all 29 relation/ACL checks passing. resource_asset is owned by sw_police_owner. BP08 readiness remains a table and the BP09 readiness projection is a view.

**Measured footprint:** the migration source payload (24 BP09 migrations plus three owner prerequisites) is 425,160 bytes (0.425 MB / 0.405 MiB). Production database size increased from 143,384,576 to 148,348,928 bytes, a 4,964,352-byte increase (4.964 MB / 4.734 MiB), below the 10 MiB installation ceiling.

**No game inventory was seeded:** resource assets, models, allocations and stock items remain at zero. Schema installation does not create permission grants or BP30 decisions. Every BP09 writer still requires a valid BP42 officer session, the applicable BP42 permission grant and an effective BP30 decision. BP38 subject_ref remains absent; BP09 uses the existing BP35 subject_kind/source_ref/attributes/idempotency event contract and does not require a BP38 schema change.

**Current verdict:** fresh-schema schema/writer layer IMPLEMENTED and installed; disposable acceptance PASS; Neon ledger/checksum/object/ACL verification PASS; end-to-end game-command integration and initial resource provisioning remain NOT YET VERIFIED. This is the authoritative current BP09 status; do not mark the full game-runtime integration green solely from database installation.