# BP-41 — Notifications and Reporting

**Project:** Saltwater  
**Division:** BP-41 of the fixed 44-division structure  
**Specification:** IMPLEMENTED_COMPACT_BASELINE — extended channels and dashboard features deferred  
**Implementation / test execution / verification (updated 29 December 2026):** The BP41 mailbox is composed over BP38 canonical records, the active police personnel directory, BP42-authorised player access, the NPC Director and the player command/API surface. Production schema installation is complete: global migration 26, BP42 migration 19, 25 canonical contracts including the 2 BP41 contracts, zero BP41 records seeded, and one validated BP39 checkpoint at watermark 26. The player can now save addressed drafts, list/reopen them, and send a saved draft once; drafts remain outside Sent until delivery is initiated. Focused workflow [`52512493146`](https://github.com/Joshuaogri/saltwater/actions/runs/52512493146) passed compile, mailbox, parser, NPC Director, player transport and UI regressions. Disposable PostgreSQL workflow [`52512577635`](https://github.com/Joshuaogri/saltwater/actions/runs/52512577635) passed, including draft persistence across service recreation and a single successor version on send. BP41 remains PARTIAL: scheduled report producers and durable external-provider receipt persistence remain outstanding, alongside the broader report catalogue and acceptance coverage.  
**Primary responsibility:** Authoritative notification and reporting workflows, rules, queues, generation and delivery state.  
**Write restriction:** No Neon write, migration, seed, import, bulk operation or production configuration change is authorised by this specification.

## 1. Purpose

BP-41 defines how Saltwater creates, governs, stores, distributes and reports operational information through notifications, alerts, reports, dashboards, digests, metrics and authorised public-accountability outputs. It establishes the authoritative lifecycle of each notification and report while preserving source ownership in the originating domain. BP-40 presents these outputs; BP-41 owns their semantics and generation/delivery state.

## 2. Binding principles

1. A notification is not its source event; a report is not the underlying source records.
2. Every output is attributable, permission-filtered, versioned and traceable.
3. Missing or inaccessible data is never represented as zero activity.
4. Preserve uncertainty, conflicting accounts, source wording and temporal distinctions.
5. No hidden offender truth, unsolicited investigative hints or omniscient NPC knowledge.
6. No report or notification itself creates an incident, case, investigation task, charge, finding or personnel action.
7. Delivery, acknowledgement and display are separate from completion of an underlying task or order.
8. Retries are bounded, idempotent and reconciled after uncertain outcomes.
9. Text is primary; all dashboards and reports have accessible text equivalents.
10. Simulation time and NPC activity freeze while the player is absent or the game is paused.

## 3. Scope and exclusions

**Included:** notification taxonomy and lifecycle; rules and recipient resolution; priorities and escalation; channels; queues, retries and acknowledgements; report catalogue/templates; generation and snapshots; dashboards and metrics; public accountability reporting; redaction, access, exports, retention, audit, observability and failure handling.

**Excluded:** source event/domain truth; case and complaint lifecycle; command policy; canonical time engine; user-interface rendering; security policy ownership; authoritative record schema and recovery; independent testing and configuration governance.

## 4. Core concepts and entities

- **Notification:** stable identity, source event, rule, recipient, priority, content/version, channel, timestamps and lifecycle.
- **Notification rule:** stable ID, owner, event selector, conditions, recipient resolver, channel, priority, suppression/escalation policy, version and activation state.
- **Delivery attempt:** notification, channel/provider, attempt number, request/acknowledgement, timestamps, result and failure reason.
- **Recipient interaction:** read, acknowledged, dismissed, archived or flagged state; does not rewrite source truth.
- **Report definition/template:** owner, purpose, query contract, fields, filters, aggregation, redaction, version and approval.
- **Report request/run:** requester or trigger, scope, parameters, source versions, template version, status, times and result reference.
- **Report snapshot:** immutable issued output or integrity reference, classification, recipients and supersession link.
- **Metric definition/observation:** formula, numerator, denominator, exclusions, unit, source, period, version and observation time.
- **Distribution/export:** recipient/destination, format, scope, actor, authorization, redactions, result and audit reference.
- **Queue/dead-letter item:** source reference, idempotency key, retry policy, attempts, last error, replay authority and state.
- **Audit/correction record:** actor/service, previous/new state, reason, source, timestamp and correction/supersession lineage.

## 5. Notification taxonomy and lifecycle

Distinguish informational message, advisory, warning, urgent/critical alert, task assignment, request, formal command notification, delivery receipt and escalation. A displayed message is not automatically a binding order. An acknowledgement does not prove compliance or task completion.

Lifecycle states include created, eligible, suppressed, queued, dispatching, delivered, partially delivered, delivery failed, delivery unknown, acknowledged, read, dismissed, archived, expired, withdrawn and superseded. Delivery state and recipient-interaction state are separate dimensions. Source events remain intact when a notification fails or expires.

## 6. Rules, recipients and priority

Rules have stable identity, owner, version, event filters, eligibility conditions, recipient resolver, channel, priority, suppression, escalation and enabled state. Event occurrence is distinct from notification eligibility and successful delivery. Resolve recipients from authoritative current roster/authority data and preserve event-time context where relevant. Re-evaluate access and eligibility before delivery.

Priority classes have explicit meanings, response expectations and escalation. Escalation is attributable and bounded; loops are prevented. Mandatory alerts cannot be muted where policy forbids it. Preferences and quiet periods affect only permitted classes. Changing a rule affects future events unless an explicit, audited replay is authorised.

## 7. Delivery channels, queues and idempotency

Channels are configurable; do not assume external connectivity. Each channel has a named owner, capability contract, acknowledgement semantics, retry policy and failure states. Do not claim external delivery without provider acknowledgement. An unavailable channel falls back only to an explicitly configured permitted channel.

Use stable idempotency keys scoped to source event, rule, recipient and channel. Persist queue state and delivery attempts. Retries are bounded. Reconcile unknown outcomes before retry. Dead-letter items retain provenance and cause. Replay requires authority and cannot duplicate an acknowledged delivery. Service restart cannot discard persisted queue state or falsely mark deliveries complete.

## 8. Reports, templates and snapshots

Reports cover operational activity, command, staffing, incidents, cases, crime, evidence, custody, legal process, courts, corrections, finance, resources, standards, complaints, civic context and system health, subject to explicit data-owner contracts.

Every report has stable identity, type, owner, scope, query/filters, period, source versions, template version, generation actor/service, timestamp, status and integrity reference. Distinguish live view, provisional result, partial output and immutable issued snapshot. Templates are versioned; changes do not rewrite prior issued reports. Regeneration preserves prior output and identifies supersession. A report never implies an unqueried source was checked.

## 9. Metrics, dashboards and public accountability

Every metric defines numerator, denominator where applicable, exclusions, period, unit, source and formula version. Distinguish count, rate, duration, proportion, estimate and qualitative assessment. Do not infer causation from correlation or present forecasts as actual observations. Small-number disclosure and repeated-query re-identification risks are controlled.

Public accountability outputs require explicit authority and recorded approval. Use approved aggregation and redaction; never unrestricted direct database extracts. Publish definitions, denominators, periods and limitations. Avoid misleading time-series comparisons when definitions or scope changed. Exclude external-city/territory activity from Saltwater statistics unless explicitly labelled external context.

## 10. Security, privacy and hidden truth

BP-42 owns authorization. BP-41 applies authorization before source retrieval, aggregation, report assembly, recipient resolution, preview, delivery, export and historical access. Redact before payloads enter caches or delivery queues. Recipient-specific redaction is independent. Counts, facets, errors and inaccessible placeholders must not leak protected record existence.

Hidden culprit/accomplice/perpetrator truth is excluded from every notification/report channel, including metadata, titles, previews, dashboards, exports, AI summaries and operator telemetry, until the exact `bingo` gate defined by governing canon is satisfied. NPC recipients receive only knowledge they plausibly observed, received or lawfully accessed. Technical operator status does not grant unrestricted domain access.

## 11. Domain ownership and integration

- BP-30 owns command policy, command authority and institutional governance; BP-31 owns complaint/professional-standards case lifecycle.
- BP-11/BP-12 own emergency communications and incident operations; BP-41 delivers authorised alert/report representations.
- BP-15 owns case identity/lifecycle; BP-16 investigative actions; BP-23 evidence custody; BP-24 forensic examination reports.
- BP-09 owns police resources; BP-34 owns finance/procurement truth.
- BP-35 owns simulation event execution; BP-37 canonical time/scheduling.
- BP-38 owns canonical records, schemas, queries and audit persistence; BP-39 recovery.
- BP-40 owns interface rendering/navigation/interactions; BP-41 owns notification/report semantics and generation/delivery.
- BP-42 authorization; BP-43 quality assurance; BP-44 configuration/change governance.

BP-41 cannot create a domain event or change the owning domain's state merely because it generated or delivered a report. Every message/report traces to a source event, query, rule or authorised manual request.

## 12. Time, pause and scheduling

Report generation and notification dispatch do not advance simulation time. Scheduled generation uses BP-37 recurrence and timezone. No schedule, escalation, notification queue or NPC delivery progression dependent on game time executes while the player is absent or the simulation is paused. Missed schedules do not silently cause catch-up simulation after resume. Any configured real-world transport retry is separate from in-game time and cannot trigger NPC/world activity. Late delivery is disclosed.

## 13. Errors, corrections and retention

Distinguish invalid recipient, permission denial, provider outage, malformed content, source unavailable, query failure, partial generation, delivery failure and unknown outcome. Missing source data is not zero. Preserve request and failure history. Corrections create new versions or supersession notices; never silently rewrite issued reports or source events. Route source-truth corrections to the owning domain. Retention and disposal are configurable and preserve audit/provenance and legal-hold requirements. Deleting a presentation copy never deletes the source event or authoritative record.

## 14. Inputs, outputs and dependencies

**Inputs:** domain events and records; approved report definitions/templates; notification rules; recipient/roster/authority state; permissions; canonical time; channel capabilities/acknowledgements; operator health observations; authorised manual requests.

**Outputs:** notification records; delivery attempts and queue state; recipient-specific payloads; report requests/runs/snapshots; metrics and dashboards; authorised exports; correction/supersession notices; audit and operational observations.

**Dependencies:** BP-01, BP-03–BP-16, BP-17–BP-24, BP-25–BP-40, BP-42–BP-44. BP-40 presents, BP-38/39 persist/recover, BP-42 authorizes.

## 15. Acceptance tests

The following criteria define required coverage. They are design criteria only; none is claimed executed.

- RPT-AT-001: Every report has a stable ID, report type, owner, scope, status, version and provenance.
- RPT-AT-002: Every notification has a stable ID, source event reference, recipient/target, channel, priority and lifecycle state.
- RPT-AT-003: Distinguish source event time, effective time, generated time, delivery time, read time and expiry time.
- RPT-AT-004: Distinguish notification, alert, report, dashboard, digest, bulletin, audit extract and operational metric.
- RPT-AT-005: Notification content is a presentation/delivery record, not a substitute for its source domain event.
- RPT-AT-006: Reports preserve their source query, filters, time range, data version and generation timestamp.
- RPT-AT-007: Report snapshots are distinguishable from live views.
- RPT-AT-008: Corrections and regenerated reports preserve prior versions and explain supersession.
- RPT-AT-009: Do not silently overwrite a previously issued report.
- RPT-AT-010: Every generated report identifies its producing service or authorised actor.
- RPT-AT-011: Every report identifies whether it is complete, partial, stale, provisional or final.
- RPT-AT-012: Partial reports identify missing sources, failed sections and limits.
- RPT-AT-013: Reports never imply that an unqueried source was checked.
- RPT-AT-014: Reports preserve uncertainty, conflicting accounts and disputed facts.
- RPT-AT-015: Reports distinguish allegation, intelligence, evidence, hypothesis, finding and adjudicated outcome.
- RPT-AT-016: Report summaries link to underlying source records.
- RPT-AT-017: Generated narrative is labelled and cannot replace original source wording.
- RPT-AT-018: Reports preserve source attribution and chain-of-custody references where applicable.
- RPT-AT-019: Reports preserve author, version, effective date and recorded date.
- RPT-AT-020: Reports can be regenerated reproducibly from a retained query definition and source version where supported.
- RPT-AT-021: Report scope is bounded and explicit; no unbounded city-wide extraction by default.
- RPT-AT-022: Report templates are versioned and have a named owner.
- RPT-AT-023: Template changes do not retroactively alter already issued report snapshots.
- RPT-AT-024: Report access is checked for every source record before content is assembled.
- RPT-AT-025: Redaction occurs before content is delivered, exported or cached.
- RPT-AT-026: Unauthorized source records are excluded without leaking their existence through counts or placeholders.
- RPT-AT-027: Sensitive reports support audience-specific redaction and controlled distribution.
- RPT-AT-028: Recipient eligibility and purpose are checked before dispatch.
- RPT-AT-029: Exported reports carry classification, handling and provenance metadata.
- RPT-AT-030: Clipboard, print, download and share functions enforce equivalent access controls.
- RPT-AT-031: Report formats preserve long text, tables, identifiers, timestamps and diacritics without silent truncation.
- RPT-AT-032: Every export records scope, format, recipient/destination and initiating actor where authorised.
- RPT-AT-033: Export failure does not leave a falsely successful delivery state.
- RPT-AT-034: Notification rules have stable IDs, owners, event filters, recipients, channels and enabled/disabled states.
- RPT-AT-035: Rules distinguish event occurrence from notification eligibility and delivery.
- RPT-AT-036: One source event cannot generate duplicate notifications through retry or repeated consumption.
- RPT-AT-037: Deduplication keys are stable and scoped to event, rule, recipient and channel as appropriate.
- RPT-AT-038: Multiple valid recipients receive separately attributable deliveries.
- RPT-AT-039: Recipient preferences cannot suppress mandatory safety-critical or command notifications where policy forbids suppression.
- RPT-AT-040: Priority levels have defined semantics and escalation rules.
- RPT-AT-041: Critical, urgent, routine and informational classes are distinguishable by text as well as visual treatment.
- RPT-AT-042: Escalation is attributable, bounded and does not create endless notification loops.
- RPT-AT-043: Delivery attempts, retries, failures and acknowledgements are recorded separately.
- RPT-AT-044: Delivery failure does not erase the underlying notification or source event.
- RPT-AT-045: Channels are configurable and may include in-interface, command desk, radio/dispatch integration, email-like fictional channels or digest, without assuming external connectivity.
- RPT-AT-046: An unavailable channel falls back only to an explicitly configured permitted channel.
- RPT-AT-047: Do not claim external delivery without confirmed provider acknowledgement.
- RPT-AT-048: Notification previews reveal only information authorised for that recipient.
- RPT-AT-049: Hidden offender truth is never included in notification body, title, metadata, counts, previews or delivery payload.
- RPT-AT-050: Notifications never provide unsolicited investigative hints or recommend what the player should investigate next.
- RPT-AT-051: NPC recipients receive only information they plausibly observed, were told or lawfully accessed.
- RPT-AT-052: Notifications to commanders reflect their actual authority and assignment at event time and current delivery eligibility.
- RPT-AT-053: Changes to recipient roles or permissions are re-evaluated before delivery.
- RPT-AT-054: Read, unread, acknowledged, dismissed and archived are distinct recipient-interaction states.
- RPT-AT-055: Opening a notification does not imply that its instruction was completed.
- RPT-AT-056: Acknowledgement is not proof of compliance or task completion.
- RPT-AT-057: Dismissal does not delete the source event or authoritative notification record.
- RPT-AT-058: Notification expiry does not delete audit history or source records.
- RPT-AT-059: Users can filter and group notifications without changing source priority or truth.
- RPT-AT-060: Notification digests preserve individual source references and original event times.
- RPT-AT-061: Quiet periods and preferences respect configured critical-alert exceptions.
- RPT-AT-062: Muted or suppressed notifications remain discoverable in authorised history where policy permits.
- RPT-AT-063: Reports can be produced for operational activity, command, staffing, incidents, cases, crime, evidence, custody, legal process, courts, corrections, finance, resources, standards, complaints and system health.
- RPT-AT-064: Each report domain has an explicit data owner and approved fields.
- RPT-AT-065: Police command reports distinguish operational demand, deployment, outcomes and performance measures.
- RPT-AT-066: Case reports distinguish case status from investigative progress and court outcome.
- RPT-AT-067: Crime reports distinguish recorded offences from allegations, intelligence and generated hidden truth.
- RPT-AT-068: Personnel reports respect sensitive HR, medical, disciplinary and security restrictions.
- RPT-AT-069: Evidence reports preserve exhibit identity, continuity and current custody state.
- RPT-AT-070: Financial reports distinguish budget, commitment, invoice, liability, payment and ledger posting.
- RPT-AT-071: Public accountability reports exclude protected personal data and hidden offender truth.
- RPT-AT-072: Public-facing statistics disclose definitions, period, denominator and known limitations.
- RPT-AT-073: Metrics do not reward unsafe quotas or encourage fabricated outcomes.
- RPT-AT-074: Metrics distinguish count, rate, duration, proportion, estimate and qualitative assessment.
- RPT-AT-075: Every metric has a definition, numerator, denominator where applicable, exclusions and source.
- RPT-AT-076: Metric calculations are versioned and reproducible.
- RPT-AT-077: Do not infer causation from correlation or present an estimate as a measured fact.
- RPT-AT-078: Small-number disclosure risks are assessed before public aggregation.
- RPT-AT-079: Reports support date/time filters using canonical BP-37 time and explicit timezone.
- RPT-AT-080: Time ranges specify inclusive/exclusive boundaries and treatment of incomplete periods.
- RPT-AT-081: Reports distinguish event time from record-entry time and later correction time.
- RPT-AT-082: Late-arriving records are identified and included/excluded according to declared report policy.
- RPT-AT-083: Historical reports retain the source version and policy applicable at generation.
- RPT-AT-084: Scheduled reports are defined but cannot execute while the simulation is paused or player absent.
- RPT-AT-085: Recurring report schedules use BP-37 recurrence and explicit timezone.
- RPT-AT-086: Missed schedules do not silently run catch-up simulations after resume.
- RPT-AT-087: Manual generation requires an explicit authorised user action.
- RPT-AT-088: Automated generation runs only from an explicitly authorised domain event or configured schedule.
- RPT-AT-089: Report generation does not advance simulation time or trigger NPC/world activity.
- RPT-AT-090: Notification dispatch is a delivery process and never itself advances simulation time.
- RPT-AT-091: Queued notifications freeze with the simulation when their delivery depends on game-time progression.
- RPT-AT-092: External real-world transport retries may occur only if explicitly configured and must not advance in-game time.
- RPT-AT-093: On resume, overdue notifications are not silently treated as timely; lateness is disclosed.
- RPT-AT-094: Report generation failure preserves the request, error and retry state without duplicating records.
- RPT-AT-095: Notification queue failure preserves source event and delivery-attempt history.
- RPT-AT-096: Retry policy is bounded, idempotent and observable.
- RPT-AT-097: Unknown delivery outcome is reconciled before retry.
- RPT-AT-098: Provider outage is distinguished from invalid recipient, denied permission and malformed content.
- RPT-AT-099: Queue backlog and age are visible to authorised operators.
- RPT-AT-100: Dead-letter items retain cause, provenance and controlled replay status.
- RPT-AT-101: Replay cannot duplicate a delivery already acknowledged.
- RPT-AT-102: Notification and report services expose actual health observations with source and timestamp.
- RPT-AT-103: Operational dashboards distinguish live, delayed, stale and unavailable measurements.
- RPT-AT-104: Service metrics include volume, latency, error rate, retry rate, backlog and delivery outcomes.
- RPT-AT-105: Database size/growth reports identify measurement time, units, scope and whether values are estimates.
- RPT-AT-106: Observability never exposes credentials, protected content or hidden world truth.
- RPT-AT-107: Operator actions, rule changes, template changes and replay actions are attributable and audited.
- RPT-AT-108: Reports and notifications have role-specific permissions for create, view, configure, approve, distribute and export.
- RPT-AT-109: Separation of duties is supported where configured.
- RPT-AT-110: Permission revocation prevents future delivery and access to protected historical content as policy dictates.
- RPT-AT-111: Search, filters, counts, previews and dashboards apply authorization before aggregation.
- RPT-AT-112: Audit logs for reports/notifications cannot be edited by ordinary recipients.
- RPT-AT-113: Retention and disposal rules are configurable and preserve required audit/provenance history.
- RPT-AT-114: Deletion of a presentation copy never deletes source event, case, evidence or authoritative record.
- RPT-AT-115: Corrections use versioning or supersession, never silent historical rewriting.
- RPT-AT-116: Recipients can flag incorrect or misleading notification/report content for correction review.
- RPT-AT-117: Correction workflow routes to the owning domain; BP-41 does not alter source truth.
- RPT-AT-118: Public releases require explicit authority and recorded approval.
- RPT-AT-119: Public reporting uses approved aggregation and redaction, never direct unrestricted database extracts.
- RPT-AT-120: Public-facing outputs never disclose protected case status or identity beyond authorised release.
- RPT-AT-121: Cross-city or external-territory statistics are excluded from Saltwater's single-city world unless explicitly labelled external context.
- RPT-AT-122: Every report and notification is text-readable without graphics or colour cues.
- RPT-AT-123: Dashboards provide equivalent tabular/text output and accessible descriptions.
- RPT-AT-124: Critical status is communicated by text, not colour alone.
- RPT-AT-125: Support keyboard and assistive-technology access to notification actions and report controls.
- RPT-AT-126: Long reports support complete pagination/download without silent omission.
- RPT-AT-127: Search results preserve report version, date and classification.
- RPT-AT-128: Interface presentation by BP-40 cannot bypass BP-41 content permissions or BP-42 security.
- RPT-AT-129: BP-41 owns report/notification semantics, rules, queues, generation and delivery state.
- RPT-AT-130: BP-40 owns presentation, navigation and user interaction, not notification truth or report generation.
- RPT-AT-131: BP-35 owns simulation event execution; BP-37 canonical time and scheduling.
- RPT-AT-132: BP-38 owns canonical records, schema, queries and audit persistence; BP-39 recovery.
- RPT-AT-133: BP-42 owns authorization; BP-43 testing; BP-44 configuration/change governance.
- RPT-AT-134: BP-30 owns command policy and authority; BP-31 complaint/standards case lifecycle.
- RPT-AT-135: BP-15 owns case identity/lifecycle; BP-16 investigation; BP-23 evidence custody; BP-24 forensic reports.
- RPT-AT-136: BP-11/BP-12 own emergency communication and incident operations; BP-41 presents authorised reports/alerts.
- RPT-AT-137: BP-09 owns police resource records; BP-34 finance and procurement truth.
- RPT-AT-138: BP-41 cannot create an incident, investigation task, case, charge, court finding or personnel action merely by issuing a report or notification.
- RPT-AT-139: Every message and report can be traced to its source event, query, rule or authorised manual request.
- RPT-AT-140: Every notification state transition records actor/service, timestamp, reason and previous state.
- RPT-AT-141: Every report generation records inputs, template version, source versions and output hash or equivalent integrity reference.
- RPT-AT-142: Every failure and correction retains original content or its immutable reference.
- RPT-AT-143: Recipient-specific redaction is applied independently, not by reusing a less restricted recipient's cached payload.
- RPT-AT-144: An alert cannot be elevated or suppressed by AI without an authorised rule and attributable action.
- RPT-AT-145: AI-generated summaries label inference and cite source records; no invented facts.
- RPT-AT-146: AI cannot reveal hidden culprit/accomplice identities before exact bingo.
- RPT-AT-147: AI cannot send unsolicited investigative hints or steer player decisions.
- RPT-AT-148: Notification content is neutral and concise; full evidence and reasoning remain in source records.
- RPT-AT-149: Do not expose internal queue identifiers, stack traces or secrets to ordinary recipients.
- RPT-AT-150: An alert with an unresolved source reference is quarantined or marked incomplete, not silently fabricated.
- RPT-AT-151: Reports clearly identify missing, delayed, conflicting or unavailable data.
- RPT-AT-152: Data corrections after report generation trigger a visible supersession or correction notice where configured.
- RPT-AT-153: Historical report snapshots remain reproducible or explicitly declare irreproducible source dependencies.
- RPT-AT-154: Retention expiry never occurs while a legal hold or configured preservation condition applies.
- RPT-AT-155: Bulk report/export requests are bounded, permission-checked and observable.
- RPT-AT-156: Bulk notification actions require explicit scope preview and confirmation.
- RPT-AT-157: Operator replay and redrive actions require authority and cannot bypass idempotency.
- RPT-AT-158: Service restart does not discard persisted queues or falsely mark deliveries complete.
- RPT-AT-159: Test and development notifications are visibly segregated from authoritative simulation output.
- RPT-AT-160: Test fixtures cannot reach real or player-facing delivery channels unless explicitly isolated and authorised.
- RPT-AT-161: An unavailable report source is represented as unavailable, never as zero activity.
- RPT-AT-162: Zero results are distinguished from failed query, inaccessible source and not-yet-generated report.
- RPT-AT-163: Report time-zone conversion preserves canonical instant and displays chosen local zone.
- RPT-AT-164: Public metrics cannot be reverse-engineered to expose a protected individual through repeated narrow queries.
- RPT-AT-165: Notification preferences are versioned and do not retroactively change delivery records.
- RPT-AT-166: Changing a rule affects only future eligible events unless an explicit audited replay is approved.
- RPT-AT-167: Rule precedence and conflict resolution are deterministic and inspectable by authorised operators.
- RPT-AT-168: Escalation recipients are resolved from current authoritative rosters and authority, not stale cached assumptions.
- RPT-AT-169: Command notifications distinguish advisory information from binding orders.
- RPT-AT-170: An order is not legally or operationally binding merely because it appears as a notification.
- RPT-AT-171: Recipients can distinguish information, request, task assignment, warning and formal command.
- RPT-AT-172: Task completion status is sourced from the owning workflow, never inferred from opening or acknowledging a message.
- RPT-AT-173: Every critical alert has an owner, expected response policy and escalation route.
- RPT-AT-174: Unowned critical alerts are surfaced as configuration defects to authorised operators.
- RPT-AT-175: Reports can be compared across periods only when definitions and scope are compatible.
- RPT-AT-176: Changes to report definitions disclose breaks in series and avoid misleading comparisons.
- RPT-AT-177: Forecasts, estimates and simulations are labelled separately from actual observations.
- RPT-AT-178: System health dashboards do not claim Neon/database availability without a current successful check.
- RPT-AT-179: Database growth and storage estimates include measurement timestamp, assumptions and uncertainty.
- RPT-AT-180: Operational reports support export only after authorization, redaction and explicit user action.
- RPT-AT-181: Source links in reports open only records the recipient is authorised to view.
- RPT-AT-182: Expired sessions cannot continue to receive protected payloads in a stale interface.
- RPT-AT-183: Notifications received while a user is offline are shown as delayed on next session if applicable.
- RPT-AT-184: Simulation-paused status is distinguished from service outage and user-session absence.
- RPT-AT-185: Report generation and delivery audit records are retained independently from notification display state.
- RPT-AT-186: All configured delivery channels have explicit ownership, supported capability and failure semantics.
- RPT-AT-187: Configuration changes are versioned, reviewed and reversible under BP-44.
- RPT-AT-188: All critical acceptance tests cover both allowed and denied access paths.
- RPT-AT-189: All test data is isolated from canonical people, cases, incidents and businesses.

## 16. Source traceability

The following source requirements are assigned to BP-41 by the authoritative 52→44 crosswalk. Wording is copied from the unchanged original source JSON.

| Source ID | Source division | Original requirement/test wording |
|---|---|---|
| S21.R02 | Culture, media, recreation and civic life | Generate schedules, attendance, public narratives and records that can affect incidents and investigations. |
| S26.R01 | Police command, policy and internal governance | Represent orders, policies, briefings, operational plans, supervision, approvals, audits, complaints, misconduct and review. |
| S30.R01 | Case management and investigative command | Create stable case IDs, ownership, classification, status, objectives, actions, decisions, reviews, deadlines, linked incidents and closure reasons. |
| S40.R01 | Complaints, oversight and public accountability | Represent public complaints, independent review, internal investigations, inspections, findings, remedies and published outcomes. |
| S45.R01 | Maps, diagrams and visual evidence | Provide optional maps, layouts, timelines, charts and forensic scene visuals when useful or requested. |
| S51.R01 | Operations, observability and maintenance | Track service health, errors, latency, job queues, resource use, database size, failed events and recovery actions. |

### Exact source requirement traceability and ownership boundary

The following are the exact source requirements assigned to BP-41 by the authoritative crosswalk. The source wording remains unchanged in `docs/governance/SALTWATER_MASTER_BLUEPRINT.json`.

| Source ID | BP-41 responsibility | Authoritative source owner / boundary |
|---|---|---|
| S16.R03 | Generate and distribute authorised service notices for infrastructure maintenance, incidents, outages and restoration; identify affected scope, source, effective period, uncertainty and update/supersession state. | BP-04 owns infrastructure/operator facts; BP-35 owns outage/restoration event execution and effects; BP-41 owns notice eligibility, content version, recipients and delivery state. |
| S21.R02 | Distribute authorised schedules, public communications, event notices and report representations; preserve organiser/source attribution, event time/place, attendance-data limitations and distinctions between original public statements and generated summaries. | BP-04 owns organisations/venues; BP-14/BP-17/BP-21 own their respective incident, participant and intelligence records; BP-35 executes causal events; BP-36 owns social context; BP-37 owns canonical schedules. BP-41 does not create event attendance or public narrative truth. |
| S26.R01 | Deliver and retain authorised notifications representing policies, briefings, operational plans, supervision, approvals, audits, complaints, misconduct and review activity. Distinguish advisory information, requests, tasks and formal command notifications. | BP-30 owns policy, command authority, approvals and institutional governance; BP-31 owns complaint/standards case lifecycle; BP-05/BP-08/BP-12 own their organisational, assignment and operational interfaces. BP-41 cannot issue, vary or validate an order. |
| S30.R01 | Produce permission-filtered case status, ownership, classification, objectives, actions, decisions, reviews, deadlines, linked-incident and closure reports with source links and snapshot provenance. | BP-15 owns case identity/lifecycle; BP-16 owns investigative actions/decisions; BP-30 owns command governance; BP-38 owns canonical persistence. BP-41 is a read/reporting consumer and cannot mutate case state. |
| S40.R01 | Generate authorised public-accountability reports and publication-ready representations of complaints, independent review, internal investigations, inspections, findings, remedies and published outcomes. | BP-30 owns institutional oversight; BP-31 owns complaint/misconduct lifecycle and findings. BP-41 owns report generation, approved redaction, distribution and publication records only. |
| S40.R03 | Present authorised, source-attributed reporting of institutional events and public-trust indicators without inventing causal effects or converting generated narratives into established facts. | BP-14/BP-30/BP-31/BP-35/BP-36 own occurrence, governance, complaint, event-causality and social-context facts. BP-41 reports those facts under approved definitions; it does not generate or alter them. |
| S45.R01 | Generate traceable report-ready timelines, charts, map annotations and other optional visual-data outputs when requested or authorised; retain text equivalents and source references. | BP-02/BP-12/BP-15/BP-16/BP-20/BP-22/BP-23/BP-24/BP-35 own spatial, incident, case, investigation, surveillance, scene, evidence, forensic and event facts. BP-40 owns presentation/rendering; BP-41 owns report semantics, scope and generated-output provenance. |
| S51.R01 | Expose attributable, time-stamped notification/report service observations, including queue/backlog, latency, errors, retry/delivery outcomes and measured database/storage-report values where supplied by an authorised measurement source. | BP-09/BP-35/BP-38/BP-39/BP-43 own source resources, event processing, persistence, recovery and quality evidence. BP-41 owns report/alert representation and delivery state; it must not claim live health or database availability without a current successful observation. |

**Source-test boundary:** The crosswalk does not map S16.T01, S21.T01, S26.T01, S30.T01, S40.T01, S45.T01 or S51.T01 directly to BP-41. Those tests remain with their mapped domain owners. BP-41's RPT-AT criteria add reporting/delivery-specific coverage but do not replace or claim execution of source tests.

## 17. Open fictional and technical configuration decisions

1. Notification taxonomy, priority levels, mandatory-alert policy and escalation thresholds.
2. Authoritative recipient resolution and event-time versus delivery-time role rules.
3. Supported delivery channels and provider acknowledgement contracts.
4. Retry limits, backoff, dead-letter review and replay authorization.
5. Report catalogue, templates, ownership and approval requirements.
6. Public-accountability publication authority and aggregation thresholds.
7. Metric definitions, denominators and performance safeguards.
8. Report snapshot format, integrity mechanism and reproducibility horizon.
9. Retention, archival, legal-hold and disposal policy.
10. Scheduled-report behaviour and game-time scheduling configuration.
11. AI summary provider, constraints and source citation presentation.
12. Operator dashboard metrics, thresholds and observation intervals.
13. Recipient preferences, quiet periods and critical-alert exceptions.
14. Export formats, classification labels and destination allowlist.
15. Correction/withdrawal workflow and recipient notification policy.
16. Queue implementation and verified persistence/recovery integration.

## 18. Completion status

- Specification: compact reference baseline is defined; the wider operational design still has unresolved channel, retention, scheduling and provider decisions.
- Implementation: compact in-memory notification/report reference service implemented, including fail-closed injected BP42 authorization hooks; durable provider composition and full operational workflows remain partial.
- Test execution: focused unit and BP30 handoff integration tests exist; the current independent BP41 focused workflow is the verification gate.
- Verification: bounded reference-service tests are checked by the focused BP41 workflow; full BP43 criterion reconciliation remains outstanding.
- Production persistence/recovery: not implemented as a complete BP38/BP39-backed BP41 service.
- Neon writes, migrations, seeds, imports and production configuration changes: none performed or authorised.
- BP42 is the security policy owner and required dependency, not a subsequent division in the implementation sequence.

## 22. Compact implementation baseline

BP41 now has a small text-first reference implementation in `runtime/bp41_notifications_reporting.py`.

**Notifications**
- Stable notification ID, source reference, rule, recipient, priority, title/body, channel, actor, tick and idempotency key.
- Duplicate requests with the same idempotency key return the original notification; conflicting replays are rejected.
- Delivery status is separate from recipient interaction (read, acknowledged, dismissed or archived).
- Delivery is only marked delivered when an explicit provider receipt is supplied. Unknown outcomes remain unknown and cannot be blindly overwritten as success.
- Recipient interactions are restricted to the notification's named recipient and require an explicit actor identity.
- Create, delivery-state mutation, recipient interaction, notification read, report read/history and report issue operations call an injected BP42 authorizer with actor, action, resource and purpose. Missing, failed or denied authorization fails closed before protected content is returned or state is mutated.

**Reports**
- Reports require explicit scope, period and unique source references.
- The BP42 operation authorizer and a separate source-scope authorisation check run before report content is assembled; an injected redaction function supplies the presentation-safe text.
- Issued and partial reports are distinguished; limitations are retained.
- Regeneration creates a new immutable report snapshot linked to the prior version; earlier snapshots remain unchanged.
- Reports are derived outputs and do not mutate source records or create domain actions.

The service is an in-memory reference adapter, not a durable queue or external delivery integration. No email, SMS, push or other provider connectivity is assumed. It does not invent source data, claim delivery without acknowledgement, or independently infer hidden offender truth. The caller must supply an authorizer that delegates to BP-42, authorised source references and a redaction adapter. The fail-closed hook is implemented and tested, but a durable BP42 provider is not yet wired into a production BP41 composition root.

Focused tests are in `tests/pkg001/test_bp41_notifications_reporting.py` and are included in the main-branch fast-feedback workflow.

**Deferred:** scheduled/escalating rule engine, external provider adapters, persistent queues/dead-letter replay, full dashboard/metric catalogue, public-accountability publication and BP-40 presentation wiring. These are not claimed complete by this compact baseline.

**Explicitly not performed:** no Neon connection, migration, write, configuration change, export or upload.

**BP41 compact baseline status:** IMPLEMENTED with BP42 authorization hooks at the reference-service boundary. Durable provider composition, persistent queues and complete recipient/channel integrations remain deferred. The independent focused workflow compiled the service and passed all 11 focused regression tests in run `48559783768`.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.


## Focused verification evidence

GitHub Actions run `48559783768` passed compilation and all 11 tests in `tests/pkg001/test_bp41_notifications_reporting.py`. This verifies the compact reference service and its BP42 authorization hooks only. Persistent queues, provider delivery, extended channels, full operational report catalogue and universal recipient/source integration remain deferred; no Neon changes were made.

## 23. Formal compact acceptance reconciliation — 2026-12-10

The active BP17–BP44 streamlined catalogue defines ten formal BP41 criteria. Their current criterion-by-criterion disposition is recorded in [BP41-criterion-evidence-register-2026-12-10.md](../../implementation/BP41-criterion-evidence-register-2026-12-10.md): **2 PASS, 7 PARTIAL, 1 UNVERIFIED**. The existing focused workflow [48559783768](https://github.com/Joshuaogri/saltwater/actions/runs/48559783768) verifies the compact in-memory reference adapter only; it does not close the outstanding operational integrations.

The most important remaining gap is not a missing catalogue: it is the connection between the existing BP41 service and the player/runtime. BP40 currently reports notifications and reports as not connected. BP41 must expose only actual owner-backed records, with BP42 authorization, and clearly distinguish empty, unavailable and failed sources. It must not invent notifications or reports.

**Current formal disposition: PARTIAL — not approved for completion.** No production Neon write, migration, seed, import, bulk operation or configuration change is authorized or implied.


## 16. Player mailbox implementation update — 2026-12-10

The BP41 Messages screen is connected to the existing player command endpoint. It supports live Inbox, Sent and Archive retrieval; active personnel directory lookup; message composition and sending; opening messages; recipient read state; and archiving. The browser does not supply identity or credentials in command arguments; the existing authenticated player gateway remains responsible for the player context.

`PostgresBP41PersonnelDirectory` performs read-only resolution against active, non-player police personnel in the canonical BP03/BP06 tables. The mailbox stores direct correspondence through the existing BP38 record store. The Simulation Director can deliver an NPC-authored message only under its BP42 `bp41.message.deliver` authority grant and only while the player is present and the runtime is running. The NPC sender reference is the existing canonical `person:<id>` identity; the actor recorded for delivery is the NPC Director.

Notifications and official reports remain distinct folders and are not populated with fabricated entries. Their event-driven notification/report services still require integration. BP41 is not complete.


## 17. Automatic event notifications — 2026-12-10

BP41 is now subscribed to the existing BP35 event engine through a trusted completion-listener contract. The listener runs only after the owning domain handler reports success and before the event work is committed. If notification persistence fails, event work follows its existing bounded retry path. BP42 authorizes the NPC Director to deliver only while the runtime is running and the player is present.

The initial rule set covers existing event codes for unit deployment issue, acknowledgement, change, start, completion and cancellation; field-activity handover; and organisational command handover. Each supported event produces one deterministic BP38 notification record keyed to the event ID. The stable event due tick is retained to make replay idempotent. Notifications are presented in a distinct Notifications folder and can be opened, marked read and archived.

This is a deliberately narrow first integration. BP12 incident intake is connected separately in Section 18. Case assignment and BP05 Chief-term lifecycle events now have verified source-event bridges. Overdue tasks and leave decisions still require their authoritative source events and recipient-resolution rules. No notification is generated for unsupported event codes. Official report generation/retrieval, delivery-attempt receipts, BP39 restart recovery and live Postgres write-path verification remain outstanding. BP41 is still PARTIAL.


## 18. BP12 incident intake notification bridge — 2026-12-10

The authenticated officer `incident report` command now uses the existing BP12 `PostgresIncidentService`. Successful incident creation and the corresponding BP35 `INCIDENT_CREATED` work item are committed atomically in one PostgreSQL transaction using the existing event-work submission function and a stable incident-based idempotency key. Failure to enqueue prevents the incident transaction from committing.

The player application's BP35 dispatcher now registers `bp12:incident:created`, a read-only reconciler that checks the canonical incident and its original creation-event causation. Once that owner handler succeeds, the existing completion listener asks the BP42-authorised NPC Director to persist the alert as a deterministic BP38 mailbox record. `INCIDENT_CREATED` is shown in the separate BP41 Notifications folder as **New incident reported**.

Focused code verification passed in [Saltwater fast feedback run 48665712477](https://github.com/Joshuaogri/saltwater/actions/runs/48665712477). This does not establish live database execution: no live PostgreSQL runtime, event dispatch, notification persistence or restart recovery was tested. Case assignment and Chief-term lifecycle notifications are now connected; overdue tasks, leave decisions and official reports remain separate work. **BP41 remains PARTIAL.**


## 19. BP15 case-owner assignment notification bridge — 2026-12-10

The authenticated player command now uses BP15's existing case ledger writer. The assignment is a compare-and-set operation: the player must supply the expected current owner (or `-` for an unassigned case), a new owner, reason, source reference and idempotency key. The player actor and current simulation tick are supplied by trusted runtime context.

Within the same PostgreSQL transaction, the writer records the append-only BP15 assignment, creates the canonical `CASE_OWNER_ASSIGNED` source event and queues its BP35 work item. The source event is the work item's causation record; the BP15 case-history identity is not incorrectly reused as a simulation-event ID. Stable idempotency keys make retries replay-safe. If the event type is unavailable, the whole transaction fails rather than leaving a changed owner without its event.

Migration `0103_bp15_case_owner_assignment_event.sql` registers the event type. The player application registers a read-only BP15 reconciler that checks the case-history row and canonical source-event attributes. On successful reconciliation, the existing BP42-authorised Simulation Director and BP38-backed BP41 completion listener create a deterministic alert titled **Case owner assigned** in Notifications.

The focused test group now includes command parsing, player command execution, PostgreSQL adapter/outbox contract, event reconciliation and application handler registration. [Saltwater fast feedback run 48670061172](https://github.com/Joshuaogri/saltwater/actions/runs/48670061172) passed compilation and the BP15 case-management, runtime orchestration, BP41 notification/reporting and player-interface groups. This remains source-code/test integration only: no live PostgreSQL dispatch, BP38 notification persistence or BP39 restart recovery has been exercised. No production Neon migration/write/import or Vercel operation was performed. **BP41 remains PARTIAL.**


## 20. BP05 Chief-term lifecycle notification bridge — 2026-12-11

The existing BP05 CHIEF_TERM_LIFECYCLE_RECORDED event is now connected to BP35 without changing the Chief decision process. Migration 0104_bp05_chief_term_event_bp35_bridge.sql adds an AFTER INSERT trigger on the immutable sw_police.chief_term_event ledger. The trigger queues a BP35 work item in the same transaction, using the canonical sw_core.simulation_event.event_id as causation and a stable source-event idempotency key. A queue failure rolls back the lifecycle event.

The player application registers a read-only BP05 reconciler. It verifies the immutable lifecycle row, event type, source reference, tick, actor and canonical event attributes before the existing BP42-authorised NPC Director can deliver a BP38-backed BP41 notification titled **Chief term update**. The notification reports a BP05 lifecycle event already recorded; it does not make renewal choices, invent player/NPC intentions or create an appointment.

The handler and migration contract have been added to the BP41 focused workflow. Focused verification passed in [BP41 focused run 48671509578](https://github.com/Joshuaogri/saltwater/actions/runs/48671509578), including the new BP05 handler and migration-contract tests. The migration has not been applied to production Neon; no live PostgreSQL event dispatch, BP38 notification write or BP39 restart recovery is claimed. BP41 remains PARTIAL.


## BP16 overdue investigative-task notifications — 2026-12-11

BP16 task deadlines are expressed in canonical simulation ticks. A recurring BP37 schedule reads the authoritative BP16 investigation snapshots once per tick and queues BP35 work only when a task due_tick is earlier than the current tick and its status remains OPEN, ASSIGNED, IN_PROGRESS or BLOCKED. Each task uses a stable digest-derived idempotency key. The BP16 read-only reconciler verifies the task remains overdue before the existing BP42-authorised NPC Director delivers the BP41 notification **Investigative task overdue** through BP38. A task that has been completed, cancelled or otherwise resolved before reconciliation is not announced. The bridge adds no new task store and does not advance time while the simulation is paused.

Focused workflow run [48672143949](https://github.com/Joshuaogri/saltwater/actions/runs/48672143949) passed, including BP16 overdue-task tests, BP05 lifecycle tests, BP41 mailbox tests, event engine tests, NPC Director tests and player HTTP transport tests. Migration 0105 registers the event type only and remains unapplied to production Neon. Live schedule dispatch and durable notification delivery/restart recovery remain unverified; BP41 remains PARTIAL.


## 21. Production installation, mailbox drafts and scheduled reports — 2026-12-29

Global migration 0026 and BP42 migration 0019 are installed in production Neon. Independent postflight confirmed global migration 26, BP42 migration 19, 25 canonical contracts (including the two BP41 contracts), zero seeded BP41 records, 397 active player grants and 22 player-command grants. One BP39 checkpoint was captured and validated at watermark 26: `3b328143-aa24-414f-be6c-309254e78560`. Total database growth from the approved baseline was 40,960 bytes, within the approved 1 MiB ceiling.

The player mailbox now supports durable addressed drafts: save, list/reopen, and send once. Drafts are not shown in Sent until they are sent. Focused workflow [52512700992](https://github.com/Joshuaogri/saltwater/actions/runs/52512700992) and disposable PostgreSQL workflow [52512577635](https://github.com/Joshuaogri/saltwater/actions/runs/52512577635) passed, including service-restart persistence and single-successor send behaviour.

The first scheduled official report is implemented in `runtime/bp41_report_producers.py`. It reads BP16's authoritative investigation snapshots, emits a redacted overdue-task count/status summary, carries source references and source versions, caps large scans as partial, and uses a stable per-period idempotency key. It is registered with the shared BP37 scheduler at 1,440 simulation-tick intervals and issues through the existing BP42-authorised Simulation Director and BP38-backed BP41 report service. The focused workflow [52513732274](https://github.com/Joshuaogri/saltwater/actions/runs/52513732274) passed all six producer tests and the complete BP41 focused suite.

**Remaining work:** Verify actual scheduled execution and report retrieval in the running game; add further official report producers; implement external-provider delivery attempts and durable provider receipt persistence. No external provider is configured. The implementation is committed to `main`; it has not been deployed as a new runtime release, and no live scheduled report execution or provider delivery is claimed. BP41 remains **PARTIAL**.


## 22. Durable provider delivery receipt ledger — 2026-12-29

BP41 now has a BP38-backed terminal delivery-outcome record. Migration 0027 registers the restricted `bp41.notification_delivery` schema contract and the BP41 `notification` source namespace; schema manifest 0027 records the migration inventory. A delivery outcome stores only notification ID, provider reference, delivery state, receipt reference, service actor and simulation tick. It does not copy notification title, body or source content.

The delivery service requires a named service actor and a provider identity. A confirmed `delivered` result must carry a provider receipt; `failed` and `unknown` outcomes cannot carry a success receipt. The BP38 idempotency key prevents duplicate records, and the service can recover the result after restart. Conflicting terminal outcomes fail closed. The running application still denies all provider service authorization; no provider is configured and this work does not initiate network delivery.

Focused verification [52514212552](https://github.com/Joshuaogri/saltwater/actions/runs/52514212552) and disposable PostgreSQL verification [52514324311](https://github.com/Joshuaogri/saltwater/actions/runs/52514324311) passed. The PostgreSQL test confirms one durable receipt record survives service recreation and contains no notification body.

**Production gate:** Migration 0027 has not been applied to production Neon. The prior approval covered only global migration 0026 and BP42 migration 0019; migration 0027 requires a separate explicit production approval and preflight. External provider configuration/activation and live delivery remain disabled. BP41 remains **PARTIAL**.
