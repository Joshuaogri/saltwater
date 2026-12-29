# BP-40 — Interface

> **Binding population policy — SW-CANON-003 (2026-12-17):** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum. BP-03 maintains an uncapped distinct-person ledger; database and security controls enforce identity, lifecycle, integrity and permissions, never an upper population threshold.


**Project:** Saltwater  
**Division:** BP-40 of the fixed 44-division structure  
**Version:** 1.1  
**Specification:** VERIFIED — all ten formal BP40 acceptance criteria passed within the exposed player-interface scope; explicit unavailable boundaries are recorded  
**Implementation / test execution / verification:** All nine player workspace groups are connected to the authenticated runtime; command confirmation, provenance, pagination and accessibility regressions passed in [BP40 focused run 48650211153](https://github.com/Joshuaogri/saltwater/actions/runs/48650211153), with GitHub Pages deployment [48649049355](https://github.com/Joshuaogri/saltwater/actions/runs/48649049355). BP43 evidence: `BP40-05-connected-player-workspaces-run-0001.md`.
**Production integration update (2026-12-28):** The Finance workspace is wired to the authenticated command runtime's BP34 PostgresFinanceStore/BP38 canonical record store. BP36 social-context records remain protected for authorised NPC/service use and are not exposed as unrestricted player data. Current focused verification passed in run `52341053237`. BP40 owns no Neon schema or migration; persistence belongs to BP34/BP36/BP38/BP39.  
**Primary experience:** Laptop-style, text-first individual-officer police simulation.  
**Write restriction:** This specification authorises no Neon write, migration, seed, import, bulk operation or production configuration change.

## 1. Purpose

BP-40 defines the complete player-facing and authorised operator-facing interface: navigation, command interaction, record views, search, workflow presentation, optional maps/diagrams, feedback, error handling, notification/report presentation, observability and accessibility. The interface is the player's operational window into Saltwater's persistent police simulation. It presents, queries and submits authorised actions to owning systems; it does not own domain facts, adjudicate outcomes, invent records or silently mutate authoritative data.

## 2. Binding principles

1. Text is permanent and primary; every essential action remains usable through text.
2. Laptop-style navigation, workspaces, records, commands and status form a practical police workstation.
3. The player controls investigative decisions; no auto-solving, steering to culprits or forced actions.
4. Hidden world truth, NPC knowledge and player-visible information remain distinct. Exact bingo is the only reveal trigger.
5. BP-40 displays domain records; owning divisions control meaning, lifecycle and mutation.
6. Original records remain distinct from summaries, AI text, visuals and derived views.
7. Permissions apply before presentation, including counts, snippets, previews, maps and notifications.
8. Never claim an action, write, connection, result or health state without confirmation.
9. Preserve narrative, uncertainty, provenance, chronology, names and source wording.
10. Graphics are optional and never replace text or authoritative source records.

## 3. Scope and exclusions

**Included:** interface shell; navigation; command catalogue/parser; player and officer workflows; search/filter/pagination; record views; case/incident/patrol/dispatch/personnel/evidence/legal workspaces; optional visuals; notification/report presentation; privacy/redaction/export; accessibility; errors; operator observability.

**Excluded:** domain truth/lifecycle; crime generation and NPC decisions; schema/transactions/persistence/recovery; security policy ownership; notification/report generation; independent test governance; configuration/change approval.

## 4. User, persona and session model

The interface distinguishes player, officer persona, administrator, operator and system/service identity as configured by BP-42. The chosen officer is the gameplay persona. Rank, position, authority, grade, clearance, qualification, posting and deployment remain separate facts owned by police divisions. A session records identity, authentication, active persona, permission context, environment, expiry and revocation. Role/persona/permission changes invalidate stale authorisation and protected caches. Technical access to a workspace never implies authority to read every record or perform every action.

## 5. Information architecture

The browser workstation and text command surface share one information architecture. The main dashboard exposes all BP01–BP44 as individually clickable blueprint entries. Opening a blueprint reveals its owned sections as clickable entries; each section opens a substantive detail view with its purpose, relevant records/lifecycle, player and NPC gameplay, evidence position and connections to other blueprints. Nested institutions and complex systems may have further levels of navigation. BP32 is the reference example: BP32 opens the Saltwater Police Academy; the Academy opens its 14 schools/offices; each school opens pathways, course catalogue, assessments, qualifications and learner records; each course/pathway opens its own detail. A clickable item must not lead to an empty or decorative page. Navigation remains compact, predictable and free of duplicated domain content. Every view identifies its parent, selected item, owning domain and current service/evidence status.

## 6. Command and action contract

Every command defines stable identifier/name, purpose, owner, arguments, validation, read-only/mutating classification, permissions, preconditions, confirmation/cancellation, idempotency, output schema, source references and audit attribution. The parser distinguishes unknown command, malformed syntax, missing argument, invalid value, ambiguous target, inaccessible target, failed precondition, denied permission, no-op, pending, partial completion and confirmed success. A timeout or error is not proof of success. Read/search/inspect are non-mutating. Mutating commands call the owning domain service and cannot bypass its rules.

## 7. Search, navigation and record views

Search supports canonical IDs, names, aliases and domain terms, distinguishing exact, partial, historical and uncertain matches. Permissions apply before result counts, ranking, snippets or previews. Filters and sorting are explicit; pagination is bounded and stable. Record views show stable IDs and authorised provenance, author, recorded/effective time, status and uncertainty. Original source, derived summary, AI narrative, correction and superseded version remain distinct. Long records are complete or clearly marked partial with a continuation route.

## 8. Domain workflow ownership

BP-40 provides coherent workflows while preserving ownership: BP-02 geography; BP-03 people; BP-04 property/businesses; BP-05–08 police structure/personnel/career/deployment; BP-09–12 resources/patrol/communications/incidents; BP-13–16 crime/cases/investigation; BP-17–24 participants/interviews/surveillance/intelligence/scenes/evidence/forensics; BP-25–29 arrest/custody/legal/courts/corrections; BP-30–34 governance/standards/training/HR/finance; BP-35–39 engine/relationships/time/records/persistence; BP-41 reports; BP-42 security; BP-43 quality; BP-44 change. Cross-domain links use canonical IDs and never create duplicate entities or transactions.

## 9. Casework and player agency

Casework distinguishes case lifecycle, investigation plans, leads, hypotheses, interviews, surveillance, intelligence, scenes, exhibits, forensic results, participants, legal actions and adjudicated outcomes. Each item retains source and status. The interface never identifies hidden offenders before exact bingo; never leaks truth through search, counts, summaries, maps, visual labels, errors, notifications, exports or accessibility text; never provides unsolicited investigative hints; and never converts allegation, intelligence, hypothesis or association into fact. The player chooses actions.

## 10. Optional visual presentation

Maps, scene layouts, timelines, diagrams, charts and forensic visuals are optional. They use canonical BP-02 spatial data and domain-owned scene/evidence records. Each visual identifies source IDs, version and transformation metadata. Measured facts are distinguished from illustrative geometry; observed events from inferred chronology; original media from derivatives. Text remains authoritative. Missing, incomplete or contradictory visual capability falls back to complete text. Visuals never alter source records or forensic conclusions. Markers and annotations have equivalent text descriptions and permissions.

## 11. AI narrative and NPC knowledge

Generated text must match authorised records, character voice, uncertainty and knowledge boundaries. Summaries are labelled and linked to sources. Canon-changing generated claims are persisted as attributable structured events by the owning system. NPC-facing outputs include only information plausibly observed, received or lawfully accessed. Conflicting claims remain conflicting until authoritative correction.

## 12. Permissions, privacy and exports

BP-42 owns permission policy; BP-40 enforces it before every read, preview, command, search, visualisation, notification preview, export, copy or share. Access is record- and action-specific. Exports apply the same redaction and hidden-truth restrictions as on-screen views. Export actions identify scope and destination. Credentials and tokens never appear in output or logs. Logout, session expiry, persona change or permission revocation clears or revalidates protected caches.

## 13. Notifications, errors and honest status

BP-41 owns notification/report semantics and delivery; BP-40 presents them. Previews are permission-filtered and deduplicated. Errors distinguish rejected, failed, pending, partial, uncertain and confirmed outcomes. On uncertain network/database outcomes, reconcile operation status before retry. Do not claim Neon connectivity without a successful current connection test. Health indicators include source and observation time and distinguish measurement from estimates or stale readings.

## 14. Accessibility, input and continuity

All essential workflows support keyboard navigation and assistive technology. Colour is never the only status cue. Headings, labels, focus order and control names are meaningful. Confirmation, cancellation and error feedback are accessible. Input validation does not destructively truncate or silently substitute characters. International names, diacritics, punctuation and long IDs are preserved. Drafts are distinct from committed records and preserved across safe navigation where supported.

## 15. Simulation time and pause

Navigation, reading, search, refresh, rendering, pagination, opening records and viewing maps do not advance simulation time. No off-screen time passes when the player exits. Time advances only through explicit authorised actions governed by BP-35/BP-37. No notification timer, autosave, background refresh, animation or delayed response may trigger NPC/world activity. Real-world session expiry is separate from in-game time.

## 16. Operator visibility and performance

Authorised operator views may show service health, connection status, database size/growth, latency, errors, queue depth, failed events, backup/recovery status and environment identity. Every metric has source and observation time; estimates are labelled. Development, test and authoritative production are distinguishable. BP-40 consumes supported APIs/contracts and does not bypass BP-38. Use bounded pagination and permission-aware caches; repeated rendering does not duplicate events. Concurrent edits expose version conflicts.

## 17. Inputs, outputs and dependencies

**Inputs:** authenticated session/persona; permission context; canonical domain records; search parameters; player commands; operation status; spatial/evidence data; reports; verified health observations; approved configuration.

**Outputs:** rendered text/optional visuals; navigation state; validated player command requests; read/search requests; export requests; accessibility descriptions; honest status feedback; authorised operator views; attributable action metadata.

**Dependencies:** BP-01–BP-39 and BP-41–BP-44. BP-40 is not a substitute owner for any domain.

## 18. Acceptance tests

The following criteria define required coverage. They are design criteria only; none is claimed executed.

- UI-AT-001: Provide a laptop-style text-first interface with stable navigation, clear workspaces, selected-record context and authorised actions.
- UI-AT-002: Support individual-officer gameplay and recruit-start workflow when selected.
- UI-AT-003: Display player identity, officer persona, rank, position, authority, grade, clearance, qualifications, posting and assignment as distinct facts.
- UI-AT-004: Keep the one-city Saltwater setting explicit; do not imply additional playable cities or territories.
- UI-AT-005: Expose predictable navigation to operations, cases, people, evidence, scenes, department, legal, resources, reports and system status.
- UI-AT-006: Distinguish navigation, current workspace, selected record and contextual actions.
- UI-AT-007: Use compact metadata without replacing authoritative narrative, evidence, statements or chronology.
- UI-AT-008: Present long records completely through readable sections or pagination; never silently omit content.
- UI-AT-009: Adapt to desktop and laptop widths without losing text workflows.
- UI-AT-010: All essential controls work without graphics, hover, colour recognition or drag-and-drop.
- UI-AT-011: Optional graphics are additive and never block access to textual records.
- UI-AT-012: Keep navigation labels and command names stable and discoverable.
- UI-AT-013: Every command defines a stable identifier, purpose, owner, arguments, permissions, preconditions and output contract.
- UI-AT-014: Distinguish read-only commands from mutating commands.
- UI-AT-015: Parse unknown command, malformed syntax, missing argument, invalid value and ambiguous target as separate errors.
- UI-AT-016: Do not guess a destructive or ambiguous target.
- UI-AT-017: Search and inspect commands never mutate authoritative records.
- UI-AT-018: Mutating commands execute through the owning domain service and cannot bypass its invariants.
- UI-AT-019: Show intended target and material effect before ambiguous or consequential mutations.
- UI-AT-020: Provide explicit confirmation and cancellation where required.
- UI-AT-021: Preserve safe draft input when a user cancels or navigates away.
- UI-AT-022: Attribute every player action to active player identity and authority context.
- UI-AT-023: Distinguish rejected, failed, pending, partial, no-op and confirmed-success outcomes.
- UI-AT-024: Never claim success before the owning service confirms it.
- UI-AT-025: Reconcile uncertain write outcomes before retry to prevent duplicate actions.
- UI-AT-026: Repeated submission of an idempotent command cannot create duplicate records or events.
- UI-AT-027: Search canonical IDs, names, aliases and relevant domain terms.
- UI-AT-028: Distinguish exact match, partial match, alias, historical identity and uncertain association.
- UI-AT-029: Apply permissions before rendering search counts, titles, snippets, previews, ranking or results.
- UI-AT-030: Expose active filters, sort order and bounded pagination clearly.
- UI-AT-031: Pagination preserves stable ordering and indicates whether more results exist.
- UI-AT-032: Display stable identifiers and authorised source/provenance metadata.
- UI-AT-033: Distinguish original source, derived view, summary, generated narrative, correction and superseded version.
- UI-AT-034: Preserve author, recorded time, effective time, timezone and uncertainty where relevant.
- UI-AT-035: Long text is complete or explicitly marked partial with a continuation path.
- UI-AT-036: Derived summaries link to source records and never masquerade as original evidence.
- UI-AT-037: Do not convert allegation, intelligence, hypothesis or association into verified fact.
- UI-AT-038: Do not silently rewrite, normalise away or correct source wording.
- UI-AT-039: Cross-domain links use canonical IDs and handle merged, retired or superseded references.
- UI-AT-040: Concurrent edits expose version conflicts instead of silently overwriting newer data.
- UI-AT-041: Case views distinguish case lifecycle from investigation activity and outcomes.
- UI-AT-042: Investigation views present plans, leads, hypotheses and actions without recommending the next step.
- UI-AT-043: Participant views preserve separate victim, witness, suspect and offender roles across cases.
- UI-AT-044: Incident and dispatch views distinguish live operational state from later case records.
- UI-AT-045: Officer views distinguish rank, position, authority, grade, clearance, qualification and assignment.
- UI-AT-046: Career views show requirements and status without silently granting promotion or qualification.
- UI-AT-047: Roster views show assignment validity and effective periods without implying unauthorised powers.
- UI-AT-048: Interview views preserve original questions, answers, recording, transcript versions and adoption state.
- UI-AT-049: Surveillance and intelligence views distinguish source material, analysis, reliability, confidence and evidential status.
- UI-AT-050: Scene and evidence views preserve access, handling, measurements, custody and provenance.
- UI-AT-051: Arrest, custody, legal, court and corrections screens distinguish authoritative stages and owners.
- UI-AT-052: Personnel, complaint and professional-standards views enforce confidentiality and conflict restrictions.
- UI-AT-053: Resource and finance views distinguish estimate, commitment, invoice, payment, asset and inventory state.
- UI-AT-054: Cross-domain workflows never create duplicate people, cases, incidents, exhibits, organisations or transactions.
- UI-AT-055: Maps, layouts, timelines, charts and forensic visuals are optional views over canonical data.
- UI-AT-056: Every visual identifies the canonical source records and data version used to render it.
- UI-AT-057: Text/source records remain authoritative if a visual is unavailable, incomplete or inconsistent.
- UI-AT-058: Spatial views use BP-02 canonical spatial identifiers and never redefine locations or boundaries.
- UI-AT-059: Timelines distinguish event, effective, recorded and observed time, timezone and uncertainty.
- UI-AT-060: Scene diagrams distinguish measured geometry from illustrative geometry.
- UI-AT-061: Evidence images and derivatives link to original exhibit identity, provenance and transformation metadata.
- UI-AT-062: Visual markers, annotations and labels have equivalent textual descriptions.
- UI-AT-063: Visual rendering never alters source evidence, forensic results or court findings.
- UI-AT-064: Unavailable graphics degrade gracefully to complete textual presentation.
- UI-AT-065: Visuals apply the same permissions and hidden-truth protections as text.
- UI-AT-066: Player-requested visuals clearly distinguish source imagery from generated illustration.
- UI-AT-067: Check session, role and record-level permission before every read, search, preview, command, visualisation or export.
- UI-AT-068: Redact protected personal information before it reaches presentation or cache layers.
- UI-AT-069: Do not reveal protected record existence through counts, snippets or error messages unless authorised.
- UI-AT-070: Keep hidden offender truth out of search suggestions, summaries, map markers, notifications, exports and accessibility descriptions.
- UI-AT-071: Reveal hidden offender truth only under the exact bingo trigger defined by BP-01 and BP-42.
- UI-AT-072: NPC-facing outputs expose only information plausibly observed, received or lawfully accessed.
- UI-AT-073: Technical administrator status does not imply unrestricted domain access.
- UI-AT-074: Permission denial does not leak protected content.
- UI-AT-075: Credentials, tokens and connection strings never appear in interface output, logs or screenshots.
- UI-AT-076: Audit metadata is protected from unauthorised read or alteration.
- UI-AT-077: Exports, clipboard and share actions enforce the same permissions and redactions as the screen.
- UI-AT-078: Session, persona or permission changes invalidate protected cached content before further access.
- UI-AT-079: Present BP-41 notifications with source, event time and authorised action context.
- UI-AT-080: Notification previews are permission-filtered and do not disclose protected case truth.
- UI-AT-081: Deduplicate repeated delivery without changing the underlying source event.
- UI-AT-082: Read/unread state is interface metadata, not domain truth.
- UI-AT-083: Errors distinguish failure, partial completion, pending state, uncertain outcome and confirmed success.
- UI-AT-084: Error messages provide actionable correction information without revealing secrets or protected records.
- UI-AT-085: Transient database/network failure never produces a false success message.
- UI-AT-086: Reconcile uncertain write outcomes before permitting a retry.
- UI-AT-087: Long-running operations show truthful pending, completed, warning or failed states.
- UI-AT-088: Health indicators identify their source and observation time.
- UI-AT-089: Do not claim Neon connectivity without a successful current connection test.
- UI-AT-090: Warnings distinguish blocking constraints, advisory notices and informational status.
- UI-AT-091: Navigation, reading, search, refresh and rendering do not advance simulation time.
- UI-AT-092: No simulation time or NPC activity advances while the player is absent or the game is paused.
- UI-AT-093: Only explicit, authorised time-advancing actions can progress the simulation under BP-35/BP-37.
- UI-AT-094: Autosave, interface timers, notifications and background refresh cannot advance game time.
- UI-AT-095: Unsaved drafts are clearly distinguished from committed authoritative records.
- UI-AT-096: Preserve draft input across safe navigation or interruption where supported.
- UI-AT-097: After uncertain writes, reconcile state before retrying or presenting a committed record.
- UI-AT-098: Support keyboard navigation and assistive technologies for every essential workflow.
- UI-AT-099: Do not convey status by colour alone; provide text labels.
- UI-AT-100: Use meaningful headings, labels, focus order and control names.
- UI-AT-101: Provide accessible confirmation, cancellation and error feedback.
- UI-AT-102: Preserve international names, diacritics, punctuation and long identifiers losslessly.
- UI-AT-103: Validate input without destructive truncation or silent character substitution.
- UI-AT-104: Logout, session expiry or permission revocation clears or revalidates protected content.
- UI-AT-105: Generated prose agrees with authorised source records, character voice, uncertainty and NPC knowledge.
- UI-AT-106: Label generated summaries and retain links to their source records.
- UI-AT-107: Any AI-generated claim that changes canon is persisted as an attributable structured event by its owning system.
- UI-AT-108: AI output cannot silently overwrite source records or adjudicated outcomes.
- UI-AT-109: Do not reveal culprit, accomplice or perpetrator identities before the exact bingo trigger.
- UI-AT-110: Do not provide unsolicited solution hints or tell the player what to investigate next.
- UI-AT-111: Do not imply NPC knowledge without a plausible observation, communication or lawful access path.
- UI-AT-112: Generated visual captions obey the same permissions and hidden-truth rules as text.
- UI-AT-113: Conflicting source records remain visibly conflicting until authoritative correction.
- UI-AT-114: Uncertain, inferred and disputed information is labelled and never promoted to fact by presentation.
- UI-AT-115: Authorised operator views expose service health, errors, latency, queues, resource use and database observations.
- UI-AT-116: Metrics distinguish measured values, estimates and stale observations.
- UI-AT-117: Database size and growth views identify measurement time, scope and units.
- UI-AT-118: Failed events, stalled jobs and recovery actions are attributable and visible to authorised operators.
- UI-AT-119: Maintenance, migration and rollback status does not imply approval or completion.
- UI-AT-120: Development, test and authoritative production environments are visibly distinct.
- UI-AT-121: Test fixtures are labelled and cannot be mistaken for canonical simulation records.
- UI-AT-122: Telemetry and errors redact credentials and protected personal/case information.
- UI-AT-123: Health status is sourced from actual checks and never invented.
- UI-AT-124: Operator actions remain subject to BP-42 permissions and BP-44 change governance.
- UI-AT-125: Use supported APIs/data contracts and do not bypass BP-38 schema or transaction ownership.
- UI-AT-126: Repeated rendering of unchanged records does not duplicate stored narrative or domain events.
- UI-AT-127: Use bounded pagination rather than unbounded city-wide data retrieval.
- UI-AT-128: Retrieve long narrative and evidence metadata without loss or misleading partial display.
- UI-AT-129: Permission-aware caches are invalidated when source permissions or records change.
- UI-AT-130: Cached content cannot outlive revocation or expose data to a newly unauthorised session.
- UI-AT-131: Time-sensitive views show source observation time and do not imply freshness when stale.
- UI-AT-132: Interface integration tests cover successful, rejected, unauthorised and uncertain workflows.
- UI-AT-133: BP-40 owns presentation and workflow, not domain truth or lifecycle.
- UI-AT-134: BP-02 owns spatial identity; BP-35 simulation execution; BP-38 schemas; BP-39 recovery; BP-41 reports; BP-42 security; BP-43 tests; BP-44 change control.

## 19. Source traceability

The following requirements/tests are mapped to BP-40 by the authoritative 52→44 crosswalk. Wording is taken from the unchanged source JSON.

| Source ID | Source division | Original requirement/test wording |
|---|---|---|
| S02.R01 | Geography, land and spatial reference | Maintain canonical districts, neighbourhoods, zones, parcels, addresses, coordinates, boundaries, terrain, coastlines and land use. |
| S02.R02 | Geography, land and spatial reference | All places, routes, incidents and properties resolve to consistent spatial IDs. |
| S02.R03 | Geography, land and spatial reference | Support textual descriptions and optional map rendering. |
| S02.T01 | Geography, land and spatial reference | No duplicate or contradictory canonical locations. |
| S02.T02 | Geography, land and spatial reference | Every operational location is addressable and spatially related. |
| S43.R01 | AI generation, narrative and player agency | Generate detailed, varied, naturalistic text consistent with records, knowledge boundaries, character voice and uncertainty. |
| S43.R02 | AI generation, narrative and player agency | Separate hidden world truth from player-visible information and from NPC knowledge. |
| S43.R03 | AI generation, narrative and player agency | Never disclose culprit/accomplice/perpetrator identities or hidden solution unless the player types exactly 'bingo'. |
| S43.R04 | AI generation, narrative and player agency | Never provide unsolicited solution hints or tell the player what to investigate next; present available records and let the player decide. |
| S43.R05 | AI generation, narrative and player agency | All generated claims that alter canon must be persisted as structured events or records. |
| S43.T01 | AI generation, narrative and player agency | No hidden truth leaks before the exact reveal trigger. |
| S43.T02 | AI generation, narrative and player agency | NPC knowledge never exceeds their plausible information. |
| S44.R01 | Text interface, commands and player workflow | Provide a laptop-style, text-first interface with clear navigation, commands, records, status and contextual actions. |
| S44.R02 | Text interface, commands and player workflow | Support individual-officer gameplay, including recruit start where selected. |
| S44.R03 | Text interface, commands and player workflow | Keep prose and source records readable while using compact presentation for navigation and metadata. |
| S44.R04 | Text interface, commands and player workflow | No essential action depends on graphics. |
| S44.T01 | Text interface, commands and player workflow | All essential workflows are operable through text commands and views. |
| S45.R01 | Maps, diagrams and visual evidence | Provide optional maps, layouts, timelines, charts and forensic scene visuals when useful or requested. |
| S45.R02 | Maps, diagrams and visual evidence | Visuals must derive from canonical spatial/evidence data and never silently contradict text records. |
| S45.R03 | Maps, diagrams and visual evidence | Keep text as authoritative source. |
| S45.T01 | Maps, diagrams and visual evidence | Every visual can be traced to the underlying canonical records. |
| S46.R01 | Database, schemas and persistence | Use Neon PostgreSQL as the persistent database and GitHub as source control, specification and migration history; ChatGPT is the user-facing AI partner/interface. |
| S46.R02 | Database, schemas and persistence | Define canonical schemas, constraints, relationships, IDs, migrations, indexes and transaction boundaries. |
| S46.R03 | Database, schemas and persistence | Store detailed narrative losslessly; normalise shared facts, reference repeated entities and avoid duplicate payloads. |
| S46.R04 | Database, schemas and persistence | Separate immutable source records/events from derived views and summaries. |
| S46.R05 | Database, schemas and persistence | Never claim live database connectivity without a successful connection test. |
| S46.T01 | Database, schemas and persistence | Schema constraints enforce identity, referential integrity, population accounting and valid lifecycle states. |
| S48.R01 | Security, permissions and information boundaries | Define user, player, officer, administrator and system roles; least privilege; secret handling; access checks and audit logs. |
| S48.R02 | Security, permissions and information boundaries | Protect hidden case truth and restricted personal information from player-facing leakage. |
| S48.R03 | Security, permissions and information boundaries | Keep credentials out of source control, narrative records and logs. |
| S48.T01 | Security, permissions and information boundaries | Unauthorised reads/writes are rejected and audited. |
| S51.R01 | Operations, observability and maintenance | Track service health, errors, latency, job queues, resource use, database size, failed events and recovery actions. |
| S51.R02 | Operations, observability and maintenance | Provide safe maintenance, migration, rollback and incident procedures. |
| S51.R03 | Operations, observability and maintenance | Separate development/test data from authoritative simulation data. |
| S51.T01 | Operations, observability and maintenance | Operational failures are detectable, attributable and recoverable. |

### Cross-cutting and governance traceability

| X07 | No hidden simulation time while player is out; pause/resume and deliberate time advancement are explicit. | BP-01,BP-35,BP-37,BP-38,BP-39,BP-40,BP-43 |
| X08 | Text-first operation; optional maps/graphics cannot be required and cannot contradict authoritative text/records. | BP-01,BP-02,BP-20,BP-22,BP-23,BP-24,BP-38,BP-40,BP-43 |
| C08 | `/canon/interface`: permanent text-first; detailed narrative/records/dialogue/evidence/chronology; visuals optional | BP-01,BP-40,BP-43 |
| P08 | `/principles/7`: player actions authoritative; no auto-solving or hidden-truth disclosure | BP-01,BP-16,BP-35,BP-40,BP-42 |
| M07 | `/out_of_scope/0..5`: second playable city; equal-depth non-police simulation; graphics prerequisite; unbounded population; unapproved Neon writes; invented completion status | BP-01,BP-02,BP-03,BP-04,BP-38,BP-40,BP-43,BP-44 |
| A09 | Visuals/timelines omitted case, incident, engine and reporting interfaces. | Expanded S45.R01. | BP-40 presents views; domain data remains authoritative. |
| A10 | Database architecture requirement omitted ChatGPT interface and connectivity/quality verification. | Expanded S46.R01. | BP-38 owns data; BP-39 persistence; BP-40 interface; BP-43 tests; BP-44 source/version governance. |
| A11 | Security roles and secret protection omitted player-facing enforcement and test coverage. | Expanded S48.R01–R03. | BP-42 owns policy; domain owners enforce; BP-40 applies presentation boundary; BP-43 verifies. |
| A12 | Operations/observability lacked operator-facing visibility. | Added BP-40 to S51.R01. | BP-41 reports/alerts; BP-40 displays; BP-43 tests. |

**Traceability count:** 35 distinct source requirement/test IDs. Mapping is not evidence of implementation or test execution.

## 20. Open design/configuration decisions

1. Final command grammar, names, aliases and help format.
2. Workspace layout and default home view.
3. Session authentication, persona switching and timeout under BP-42.
4. Search ranking, pagination defaults and maximum result sizes.
5. Draft/autosave semantics and reconciliation after uncertain writes.
6. Export formats, redaction templates and approved destinations.
7. Accessibility target and formal test matrix.
8. Supported optional visual formats and rendering capability.
9. Operator metrics, thresholds, refresh cadence and health-check sources.
10. Error taxonomy and user-facing wording.
11. AI summary labelling and source-link presentation.
12. Localisation policy, if any.
13. Offline/read-only behaviour during provider outage.
14. UI state clearing on logout, persona or permission change.
15. Exact BP-41 notification/report integration contracts.
16. Visual identity and design tokens.

## 21. Completion status

### Formal criterion evidence snapshot

| Formal criterion | Verified disposition | Evidence boundary |
|---|---|---|
| BP40-AT-01 — Text-first operation | PASS | Canonical player console exposes supported gameplay commands; all nine workspace groups are reachable through sidebar, dashboard and `workspace <id>`. Unavailable services are identified explicitly. |
| BP40-AT-02 — Role-aware presentation | PASS | Browser calls require the player session credential; the trusted runtime resolves the player binding and re-authorizes every command before dispatch. The single human player remains distinct from NPC roles. |
| BP40-AT-03 — Clear state and next action | PASS | Loading, loaded, sign-in-required, unavailable and error states are explicit; every register provides a direct route to exact-ID inspection. |
| BP40-AT-04 — Stable references | PASS | Owner registers and BP04 search preserve canonical IDs. The UI requires exact IDs for detail commands and does not guess ambiguous targets. |
| BP40-AT-05 — Error handling | PASS | Typed parser errors, missing adapters, transport failures and safe backend error responses are covered by regression tests. |
| BP40-AT-06 — Confirmation for consequential actions | PASS | Mutating and lifecycle commands show the exact command in a confirmation prompt. Cancellation preserves the draft and sends no API request. |
| BP40-AT-07 — Search and summaries | PASS within exposed scope | BP04 search/detail shows available source, status, record time and uncertainty; all result panels identify owner command and retrieval time. Owner metadata is preserved; missing fields are not inferred. Exact IDs lead to owner detail commands. Universal cross-domain search is not advertised. |
| BP40-AT-08 — Pause and time | PASS | Existing player/workspace tests verify read-only navigation and inspection across READY, RUNNING, PAUSED and STOPPED without advancing world tick. |
| BP40-AT-09 — Accessibility and usability | PASS within tested scope | Skip navigation, visible keyboard focus, focusable result regions, accessible statuses, responsive text-first layout and 40-line pagination are covered by browser regression tests. This is practical accessibility verification, not external WCAG certification. |
| BP40-AT-10 — Security and evidence | PASS within exposed scope | Exact `bingo` reveal protection, authenticated command dispatch and BP41/BP42 owner-boundary tests pass. No autocomplete, export or visual-evidence surface is exposed. BP41 is visibly unavailable rather than fabricated. |

**Verification evidence:** [BP40-05 connected-workspace evidence](../../implementation/test-evidence/BP40-05-connected-player-workspaces-run-0001.md). Focused run 48649049226 passed 27 browser tests, 115 Python tests and 7 HTTP transport tests; GitHub Pages deployment 48649049355 succeeded.

**Overall BP40 disposition: VERIFIED.** The Finance workspace uses the BP34 durable store through the existing authenticated runtime. BP36 remains permission-protected. BP41 notification/report data is still explicitly unavailable rather than fabricated. BP40 owns no Neon schema; no Render or Vercel operation was performed in this update.

> **Historical snapshot notice:** Sections 22–30 preserve implementation notes written before the completed workspace/runtime integration. Their PARTIAL/open statements describe those earlier commits and are superseded by the current verified status in section 21 and BP40-05 evidence.\n\n## 22. Compact implementation baseline

BP40 is implemented by reusing the existing player-facing runtime rather than introducing a second interface stack.

- `runtime/player_interface.py` is the player command router and presentation boundary.
- `runtime/player_commands.py` is the single typed command catalogue/parser and help source.
- `runtime/player_workspace.py` provides the fixed compact workspace catalogue and bounded back-navigation.
- The existing runtime kernel owns start, pause, resume, quit and world-tick behaviour. Read-only navigation and inspection do not advance simulation time.
- The human player is the only player. Other officers, dispatchers, commanders and organisations are NPC/game entities controlled by the NPC Director; no separate real-world officer login is introduced by this interface baseline.
- Commands delegate to their owning domain services. The interface does not replace domain rules or fabricate successful writes.
- Hidden case truth remains protected; only the exact `bingo` command invokes the injected reveal boundary. Help and ordinary player views do not disclose the hidden solution.
- The interface remains text-first. Optional maps and graphics are not required for essential gameplay.
- Existing property/address/business lookup is an injected BP04 service. Missing adapters are reported as unavailable rather than simulated as connected.
- Workspaces are deliberately simple navigation areas; unavailable domain panels are not represented as completed features.

The compact main-branch regression group runs:
- `tests.pkg001.test_player_commands`
- `tests.pkg001.test_player_workspace`
- `tests.pkg001.test_player_interface`

It covers parser/catalogue stability, workspace navigation, player profile, read-only behaviour, lifecycle controls, property lookup adapter behaviour and the exact hidden-truth reveal boundary.

Advanced search across every domain, full case/evidence/custody workbenches, exports, permission-filtered previews, notification integration, accessibility certification and optional visual rendering remain dependent on their owning divisions and future integrations. They are not claimed complete by this compact baseline.

**Explicitly not performed:** no Neon connection, migration, write, configuration change or data upload.

**BP40 compact baseline status:** VERIFIED. The earlier regression run `48559583590` and current focused run `52341053237` passed. The current 10 formal BP40 criteria remain verified within the exposed interface scope; BP41 notification/report integration remains separately owned and unavailable.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.


## Focused verification

The compact command/workspace interface passed independent workflow run `48559583590`, which compiled the existing player command, interface and workspace modules and ran `test_player_commands`, `test_player_workspace` and `test_player_interface`. This verifies the compact text-first baseline only; it does not promote the full 10 formal criteria or claim universal BP42/accessibility coverage.


## 23. Expanded clickable browser workstation

The private browser workstation in `website/index.html`, `website/app.js`, `website/styles.css` and `website/academy-data.js` provides the navigable visual presentation of BP-40. The Python command interface remains a parallel text-first entry point; neither interface owns domain truth.

### 23.1 Navigation hierarchy

1. The Saltwater home dashboard lists all 44 active blueprints. Each BP card and sidebar entry opens that blueprint.
2. Every blueprint page presents its own sections as clickable cards. The section opens a dedicated view rather than remaining a static label.
3. Each section view offers deeper clickable views for overview, records/lifecycle, player and NPC gameplay, and blueprint connections.
4. A nested institution may define its own information architecture below the BP level. The Academy is the reference model and is not limited to a single generic training page.
5. Navigation supports direct links, browser history/hash routes, back-to-parent controls and return to the 44-blueprint dashboard.
6. Pages must remain useful at desktop, laptop and narrow mobile widths, with keyboard-operable native controls and clear labels.

### 23.2 BP32 Academy reference implementation

The Academy landing page presents Recruit School; General Police School; Continuing Professional Development School; Supervisory Development School; Command College; Intelligence College; Detective and Investigations School; Forensic and Scientific School; Aviation and Flight School; Traffic and Road Policing School; Public Order and Major Incident School; Specialist Operations School; Leadership, Excellence and Professional Development College; and the Honours and Decorations Office.

Each school opens a school page with clickable pathways, courses, examinations/assessments, qualifications/awards and learner-record views. Individual course and pathway entries open detailed pages covering purpose, learning design, assessment, progression and resulting records. Recruit School exposes its eight mandatory foundation modules. Intelligence College exposes five progression levels. Aviation exposes candidate-to-examiner progression and recurrent qualification checks. The Honours Office distinguishes referral, individual contribution assessment, recommendation, board decision, citation and service-record entry; mere participation in an operation does not automatically earn an award.

### 23.3 Truthful integration boundary

The browser pages are navigation and design views. They must not invent learner enrolments, examination results, awards, officer profiles, cases or live service health. Existing BP32 course records remain the source for connected training facts. NPC instructors, assessors, registrars and boards are operated by the NPC Director. The Academy does not grant rank, posting, operational authority, aircraft assignment or mission authority.

No new database, production Neon write, migration, seed, external learning platform, Vercel deployment or public deployment is part of this interface increment.

### 23.4 Initial acceptance coverage

The clickable navigation increment maps to BP40-AT-01 (text-first operation), BP40-AT-03 (clear state and next action), BP40-AT-04 (stable references), and BP40-AT-09 (accessibility and usability). Browser catalogue tests verify the 14-school structure, eight recruit modules, five intelligence levels, aviation qualification progression, individual honours assessment records and required content sections. JavaScript syntax is checked in the BP40 focused workflow. Run `48579307401` passed the Python command/workspace/interface suites, JavaScript syntax checks and Academy/navigation catalogue tests. Reproducible evidence: [BP40-03 clickable navigation run 0001](../implementation/test-evidence/BP40-03-clickable-blueprint-and-academy-navigation-run-0001.md). This is bounded browser-navigation evidence; it does not complete BP40 or establish live domain-service integration.


## 24. Domain-specific nested workspaces for BP01–BP44

The browser workstation now loads `website/blueprint-workspaces.js`, a domain-specific workspace catalogue for all 44 active blueprints. Each profile states the blueprint's purpose, player-facing decisions, NPC Director responsibilities, canonical record families, lifecycle outline and connected blueprint references. It is explanatory design metadata and does not represent live domain data.

Every clickable blueprint section opens five detailed views:

1. **Purpose and scope** — why the section exists and how it fits its owning blueprint.
2. **Gameplay workflow** — ordered stages and the owner-controlled state transitions.
3. **Records and history** — record families, stable identity, provenance, history and ownership boundaries.
4. **Player and NPC roles** — player decisions and NPC Director responsibilities.
5. **Connected blueprints** — clickable links to the relevant BP workspaces.

Cross-blueprint navigation uses the existing BP identifiers; records are linked by reference rather than duplicated. The BP32 Academy remains the reference for a nested institution with its own school, pathway, course, assessment, qualification and honours pages.

### Verification evidence

The focused workflow [48581396672](https://github.com/Joshuaogri/saltwater/actions/runs/48581396672) passed:
- Python compile and 56 player command/workspace/interface tests;
- JavaScript syntax checks for the browser application and both content catalogues;
- nine catalogue/rendering tests verifying the 14-school Academy, Recruit and Intelligence pathways, Aviation and Honours content, all 44 blueprint workspace definitions, and rendered navigation targets for every blueprint section and five detail views.

Detailed evidence: [BP40-04 domain-specific workspaces](../implementation/test-evidence/BP40-04-domain-specific-workspaces-run-0001.md).

### Remaining boundary

This increment verifies content definitions and navigation source, not every browser click in a live browser. The authoritative player/runtime bridge, comprehensive BP42 output enforcement, full accessibility/usability acceptance and the complete ten-criterion BP40 catalogue remain open. BP40 remains **PARTIAL**.


## 25. Contextual shortcuts to existing player screens

Blueprint overview and nested section-detail pages now show context-sensitive links to existing functional screens where available. The verified mapping is BP02 to the city map; BP04 to property, business and organisation directories; BP32 to Academy/training; BP38 to record search; BP40 to the player console; and BP43 to acceptance/evidence. The same shortcuts appear within section detail pages.

The focused workflow [48582035136](https://github.com/Joshuaogri/saltwater/actions/runs/48582035136) passed all 11 browser/catalogue/rendering tests, including route-target checks for the contextual links. This is a navigation connection only; it does not expand the underlying data or action capabilities of the destination screens. BP40 remains PARTIAL.


## 26. Keyboard navigation and focus handling

The browser workstation now provides a skip-to-main-content link, visible `:focus-visible` indicators, an `aria-current="page"` marker on active navigation entries and focus transfer to the main content region after route changes. The BP40 focused workflow [48582417935](https://github.com/Joshuaogri/saltwater/actions/runs/48582417935) passed all 12 browser/catalogue/rendering tests, including keyboard-navigation regression checks. This is a bounded keyboard usability improvement; screen-reader testing and formal accessibility certification remain open. BP40 remains PARTIAL.


## 27. Local navigation command console

The player console now executes a deliberately bounded set of website-navigation commands: `help`, `where`, `home`, `map`, `records`, `property`, `businesses`, `organisations`, `academy`, `tests`, `workspace BP01–BP44` and `back`. It does not execute police/gameplay commands. Unsupported commands return an explicit not-connected response without changing game state. Nested blueprint and BP32 Academy routes retain their owning BP as the active sidebar selection.

The focused workflow [48583074044](https://github.com/Joshuaogri/saltwater/actions/runs/48583074044) passed all 14 browser/catalogue/rendering tests, including local console command and nested-route coverage. The authoritative player/runtime bridge remains disconnected, so gameplay commands remain unavailable. BP40 remains PARTIAL.


## 28. Existing authenticated runtime bridge and browser boundary

The existing player runtime and host adapter are reused: PKG-005 resolves the authenticated player session and immutable player binding, and PKG-006 forwards the authorised command. The browser uses the standalone Render player API at `https://saltwater-player-api.onrender.com`; it does not connect directly to Neon.

The browser sign-in form sends the configured player access key to `POST /api/player/bootstrap`. The returned short-lived bearer credential remains in page memory only. Gameplay commands are sent to `POST /api/player/command` with that credential. The API and existing permission gateway remain authoritative; browser navigation is handled locally and does not advance simulation time.

This is the active integration path. Earlier Vercel deployment and cookie-based transport notes below are superseded and are not the current architecture. No Vercel operation is required or authorised. No production Neon upload, import, migration or write is part of this interface work.

## 29. Runtime bridge verification

The focused BP40 workflow compiles the existing command runtime and host adapter, runs their HTTP transport and interface tests, checks browser JavaScript syntax, and exercises local navigation plus the authenticated command request using a mocked browser transport.

The focused run [48640967308](https://github.com/Joshuaogri/saltwater/actions/runs/48640967308) passed all five workflow steps, including the browser test proving that a gameplay command is sent once to the Render command endpoint with the in-memory bearer credential. This verifies the browser-to-API request contract and the backend component suites; it is not a live production sign-in or end-to-end gameplay session test.

## 30. Historical snapshot — remaining BP40 work at that stage

BP40 remains **PARTIAL**. The working command bridge is a meaningful integration step, but it does not complete the original interface catalogue. The remaining work is to connect the most useful record and workflow screens to their owning services, ensure every visible action has a real result or an honest unavailable state, and complete the original BP40 acceptance mapping for permissions, record presentation, accessibility, errors, privacy and continuity.

The current record-search page is connected to the existing BP04 property/address/business lookup. Other domains are presented only through their verified owner list/status commands; this is not universal cross-domain search. People, property lifecycle, police, cases, evidence and justice records must not be shown as searchable until their owning services are verified and safely exposed. Existing blueprint and Academy pages remain descriptive catalogue views unless backed by real records. No domain records, learner progress or NPC activity may be invented by the interface.

## 31. Connected player workspace panels

The browser workstation now exposes the fixed player workspace groups as pinned routes and dashboard links: Operations, Cases, People, Evidence/Scenes, Department, Legal/Custody, Resources/Finance, Reports/Notifications and System Status. Each group uses one shared panel renderer and sends its selected read-only command through the existing authenticated Render player API. The player session remains in page memory; domain services remain authoritative.

Connected read-only commands include:
- Operations: `dispatch`, `status`, `where`.
- Cases: `investigation list`, `interview list`, `surveillance list`, `intelligence list`.
- People: `profile`, `career`, `training list`, `hr list`.
- Evidence/Scenes: `scene list`, `evidence list`, `forensics list`.
- Department: `chief status`, `governance list`, `standards list`, `training list`.
- Legal/Custody: `arrest list`, `custody list`, `legal list`, `court list`, `corrections list`.
- Resources/Finance: `hr list`, `finance list`.
- Reports/Notifications: existing `intelligence list` and Academy catalogue views only.
- System Status: `status`, `workspaces`, `where`, `help`.

The panels are read-only. They do not create sample records or duplicate domain storage. A command that is not supported by the existing runtime is not represented as connected. In particular, the BP41 notification/report service is not yet composed into the player runtime and remains an explicit integration gap; the Reports/Notifications route does not claim to display BP41 notifications or issued reports.

The focused BP40 workflow [run 159](https://github.com/Joshuaogri/saltwater/actions/runs/48643889645) passed all 20 browser navigation/catalogue tests, Python command/workspace/interface tests, HTTP transport tests and browser JavaScript syntax validation. GitHub Pages deployment [run 27](https://github.com/Joshuaogri/saltwater/actions/runs/48643889714) succeeded. This verifies the browser request wiring and static navigation contracts, not a live authenticated player session or BP41 service integration.

Historical pre-integration note. Superseded by the completed acceptance mapping in section 21 and the reproducible BP40-05 evidence file.


## 32. Read-only workspace panels, confirmation and long output

The shared player workspace panels are restricted to existing read-only list/status/profile commands. In particular, the People panel uses `training list`; it does not call `academy my-training`, which can create a recruit cohort on first use. Recruit enrolment remains an explicit player-console command and is covered by the consequential-command confirmation step.

The player console now asks for confirmation before runtime lifecycle changes, recruit entry and domain mutation commands. Cancelling leaves the command draft in the input and does not send a request to the player API. Read-only list, status, profile, help and navigation commands do not trigger this prompt. The owning backend still validates and authorizes every submitted command; this browser confirmation is an additional player-agency safeguard, not a replacement for server authorization.

Runtime results use complete text in bounded, scrollable, line-wrapped regions with 40-line client-side pages, previous/next controls, an accessible live region, and descriptive labels/controls for workspace load buttons. Result regions are keyboard-focusable. The interface retains visible keyboard focus, skip navigation and active-route semantics.

Focused verification [run 219](https://github.com/Joshuaogri/saltwater/actions/runs/48650211153) passed 27 browser tests, 115 Python command/interface/host/owner-boundary tests, 7 HTTP transport tests and JavaScript syntax validation. GitHub Pages deployment [run 70](https://github.com/Joshuaogri/saltwater/actions/runs/48649049355) succeeded. No new command, data store, migration or production Neon write was introduced.


## 33. Reproducible connected-workspace evidence

The current connected-workspace, command-confirmation, search-provenance and long-result usability increment is recorded in [BP40-05 connected player workspaces evidence](../../implementation/test-evidence/BP40-05-connected-player-workspaces-run-0001.md). The evidence file records the exact commit, focused workflow, deployment, test counts and boundaries.

The formal ten-criterion BP40 catalogue remains the sign-off denominator. The successful focused run proves the tested browser/runtime contracts and regression assertions; it does not by itself promote every criterion or the division to VERIFIED.
