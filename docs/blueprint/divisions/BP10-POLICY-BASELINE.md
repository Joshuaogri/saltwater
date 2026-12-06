# BP10 Operational Policy Baseline — SW-BP10-OPERATIONAL-POLICY-V1

**Status:** adopted design baseline for the fictional Saltwater simulation  
**Owner:** BP10 Patrol Operations  
**Binding interfaces:** BP02 geography, BP08 units/deployment, BP09 resources, BP11 dispatch, BP12 incidents, BP30 governance, BP32 qualifications, BP33 attendance/fatigue, BP35 world events, BP37 clock/scheduler, BP38 retention, BP41 reporting, BP42 authorisation.

This baseline resolves the 25 design decisions listed in BP-10 §25. Values owned by another blueprint are consumed through that blueprint's interface; BP10 does not duplicate or override them.

| # | Decision | Adopted rule | Authority / configuration owner |
|---:|---|---|---|
| 01 | Beat count, names and boundaries | No fixed count is invented. Patrol beats reference canonical BP02 geography and road-network IDs. A beat is created only against approved geographic source records. | BP02 geography; BP10 beat-plan owner |
| 02 | Staffing and minimum crew | Use BP08 unit-profile minimum crew and deployment membership. No BP10 staffing table or duplicate roster is created. | BP08 |
| 03 | Patrol modes and qualifications | Derive mode and capability from BP08 unit type and BP32 qualification/readiness. Unknown or unsupported unit modes fail closed. | BP08/BP32 |
| 04 | Coverage objectives | Coverage objectives, target presence minutes and checkpoint sets are explicit versioned beat-plan fields. No citywide minimum or target is fabricated. | BP10 plan owner; command approval |
| 05 | Route and checkpoint design | Route graph comes from accepted BP02 road segments. Checkpoints must reference canonical BP02 locations. Deterministic least-cost routing; no path or unresolved access means no route. | BP02 geography; BP10 route service |
| 06 | Response mode and activation | BP10 activity begins only from an authorised BP08 deployment/task. Dispatch and emergency activation authority remains with BP11 and the relevant incident/command policy. | BP11/BP12/BP30 |
| 07 | Visibility and encounter influence | No automatic public-order or encounter influence is applied by default. BP35 may provide versioned, evidence-backed influence parameters later. | BP35 |
| 08 | Public-contact categories | Use the fixed BP10 contact categories in proposal 0191. Unknown identity remains unknown; self-report is not treated as verified identity. | BP10; BP42 access |
| 09 | Traffic/roadside workflow | Use the BP10 contact/traffic records in proposal 0191. Vehicle readiness remains BP09; dispatch and incident control remain BP11/BP12. | BP10/BP09/BP11/BP12 |
| 10 | Officer check-in and stale location | Attendance is authoritative from BP33; movement is an append-only BP10 event. No raw GPS stream or arbitrary stale-location timeout is created. Any future check-in interval is a versioned BP33/BP37 policy. | BP33/BP37 |
| 11 | Assistance/distress escalation | Record urgency and request provenance in BP10. BP11 owns acknowledgement/dispatch; BP37 owns timers and escalation scheduling. Emergency requests outrank urgent and routine requests; no request is silently closed. | BP11/BP37 |
| 12 | Fatigue and workload | BP10 consumes BP33 fitness, rest and workload eligibility. It does not create a second fatigue or leave model. | BP33 |
| 13 | Shift-end handover | Require distinct active source and receiving deployments, same task and deployment type, distinct active officers, recorded location/authority, current simulation tick, offer and explicit acceptance. Decline/withdraw leaves responsibility with the source unit. | BP10; BP08/BP11/BP33 |
| 14 | Supervisor review thresholds | Every missed checkpoint and every returned report enters review. Coverage variance is measured, not automatically penalised. Any future numeric route-variance threshold belongs in versioned command policy. | BP10; BP41 for performance thresholds |
| 15 | Body-worn recording | Disabled. Saltwater is text-first: no audio, video or body-worn footage is generated or stored. | BP10/BP38 |
| 16 | Interagency requests | BP10 creates a source-bounded BP30 referral only. It remains queued until BP30 acknowledges/authorises it. No external action is performed on a queued request. | BP30/BP42 |
| 17 | Specialist patrol categories | Consume BP08 unit categories and BP32 qualifications. BP10 does not maintain a competing specialist catalogue. | BP08/BP32 |
| 18 | Performance measures | BP10 supplies source counts, checkpoint outcomes and verified activity ticks. BP41 owns metric definitions, denominators, intervals, targets and published interpretation. | BP41 |
| 19 | Travel simulation | SW-BP10-PATROL-TRAVEL-POLICY-V1: pedestrian 80 m/tick; motor vehicle 500 m/tick. These are fictional simulation movement costs, not civil-time ETAs. Dynamic congestion/weather/closures require BP11/BP35 evidence. | BP10 route service; BP11/BP35 conditions |
| 20 | Retention and access | All reads are BP42-authorised. Store structured activity/movement/checkpoint references only; no raw GPS stream. Retention and disposal follow BP38; data-bearing resources require sanitisation evidence. | BP42/BP38 |
| 21 | Pursuit and urgent following | BP10 does not authorise or autonomously initiate pursuit. BP11 command and BP30 authority determine whether a pursuit task may exist. | BP11/BP30 |
| 22 | Priority arbitration | BP11 owns dispatch priority, override and queue arbitration. BP10 does not reorder dispatch or bypass an active commitment. | BP11 |
| 23 | Planned versus actual presentation | Always display planned coverage separately from reached, missed and unverified checkpoint evidence. Planned minutes never imply actual presence. | BP10 |
| 24 | NPC initiative and supervisor notification | NPCs may select a feasible planned patrol opportunity only when present, qualified, equipped, available and free of conflicting commitments. They do not self-dispatch, enforce or invent evidence. Notifications route through BP11/BP37. | BP10/BP08/BP09/BP11/BP33/BP37 |
| 25 | Routine field-report review | Every submitted terminal field report requires independent review by a different active officer. Returned reports are amended as a new immutable version; accepted reports are not overwritten. | BP10/BP42 |

## Enforcement notes

- These decisions are design defaults, not authority to write production Neon.
- Cross-division work is reference-based. BP10 never creates BP15/BP16 case records, BP19 interview records, BP20 surveillance tasks, BP21 intelligence records, BP22 scene records, BP23 exhibits, BP25 arrests, BP26 custody, BP30 approvals, BP31 conduct cases, BP35 world events or BP41 performance measures.
- A queued external handoff is not an acknowledgement or acceptance. The target division remains the owner of its response.
- Missing authority, evidence, geography, personnel, qualification, resource readiness or valid route causes a fail-closed outcome.
- Numeric policy changes require a new version and provenance; they are not silently edited into an active simulation.
