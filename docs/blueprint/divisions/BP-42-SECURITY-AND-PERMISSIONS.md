# BP-42 — Security and Permissions

> **Binding population policy — SW-CANON-003 (2026-12-17):** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum. BP-03 maintains an uncapped distinct-person ledger; database and security controls enforce identity, lifecycle, integrity and permissions, never an upper population threshold.


**Project:** Saltwater  
**Division:** BP-42 of the fixed 44-division structure  
**Specification:** APPROVED — included in the approved BP-01–BP-44 project blueprint  
**Implementation / test execution / verification:** COMPACT GAME-ACCESS BASELINE IMPLEMENTED; full domain integration and comprehensive acceptance remain PARTIAL — see sections 24–29  
**Primary responsibility:** Identity trust, authentication, authorization, access control, information protection, secrets and security audit.  
**Write restriction:** No Neon write, migration, seed, import, bulk operation, credential change or production security-policy deployment is authorised by this specification.

## 1. Purpose

BP-42 defines the security architecture governing who or what may authenticate, access information, issue commands, mutate records, administer systems, disclose data and perform privileged operations in Saltwater. It protects the fictional world's integrity, player agency, private information, evidence, institutional records, hidden case truth, infrastructure credentials and the separation between development and authoritative runtime environments.

Security is enforced at the authoritative service/data boundary. A hidden button, obscured identifier, interface route or AI instruction is not an access control. Every read, write, search, aggregation, export, delivery, visualisation and administrative operation must be checked against current principal, resource, action, purpose and policy context.

## 2. Binding principles

1. Deny by default; grant least privilege only through explicit, attributable policy.
2. Authentication proves identity; authorization separately determines each permitted action.
3. Player, officer persona, administrator, operator, developer, service and system identities are distinct.
4. Rank, position, grade, authority, clearance, qualification and assignment do not automatically confer identical privileges.
5. Enforce authorization at owning services, not merely in BP-40 presentation.
6. Apply controls to APIs, commands, search, reports, notifications, maps, media, exports and caches.
7. Protect hidden world truth and the exact `bingo` gate centrally.
8. Secrets never enter source control, narrative records, ordinary logs or player-facing output.
9. Security actions are attributable, auditable, reviewable and versioned.
10. Security processes do not advance simulation time or NPC activity while paused or absent.
11. Do not invent provider capabilities; verify implementation before claiming protection or connectivity.
12. Security controls do not alter domain truth or bypass owning-domain lifecycle rules.

## 3. Scope and exclusions

**Included:** principal/session model; authentication; authorization; role/attribute/purpose policies; service identities; least privilege; access lifecycle; classification; sensitive-data controls; secrets; API/input security; output/media security; search/cache/export controls; audit; monitoring; incident response; environment separation; policy administration; recovery security.

**Excluded:** canonical person/personnel identity ownership (BP-03/BP-06); police command authority (BP-05/BP-30); domain record lifecycle/schema ownership (BP-15/BP-38); simulation event execution (BP-35); canonical time (BP-37); persistence/recovery execution (BP-39); interface rendering (BP-40); notification/report semantics (BP-41); independent testing governance (BP-43); formal configuration/change governance (BP-44). BP-42 supplies mandatory security contracts to these domains.

## 4. Principal, identity and session model

Human accounts, player principals, officer personas, institutional actors, administrators, operators, developers, service principals, system principals and isolated test principals are distinct classes. Every principal has stable ID, owner, status, authentication binding, effective permissions, policy version, lifecycle and audit references. Canonical person identity remains BP-03/BP-06 owned; BP-42 references it and does not create duplicate people.

Session states: requested, authenticating, authenticated, active, step-up-required, restricted, expired, revoked, locked and terminated. A session records issue/expiry, principal, authentication context, active officer persona where relevant, environment, revocation version and correlation ID. Logout, expiry, disablement, persona change and critical permission revocation invalidate protected state and caches. Session expiry uses real security time and cannot progress NPCs or game time.

## 5. Authentication

Authentication mechanisms are configurable and must use verified provider capabilities; no particular external identity provider is assumed. Support secure credential handling, session protection, rate limits, account recovery, optional multi-factor/step-up checks and prompt revocation as configured. Authentication failure messages must not reveal whether a protected account or record exists. Authentication success never implies domain access.

Human and service authentication are distinct. Service credentials have named owners, workload purpose, restricted scopes, rotation and revocation. A service cannot impersonate a human without explicit, auditable delegation. Secrets are supplied through approved secret management and are never committed to GitHub or exposed to the player-facing interface.

## 6. Authorization architecture

Authorization is a decision over principal, action, resource, resource attributes, requested purpose, context, effective time and policy version. The implementation may combine role-based, attribute-based and relationship/context-based rules, but the final decision is explicit and deterministic.

Permission dimensions include read, list, search, inspect, create, edit, amend, approve, issue, assign, execute, disclose, export, delete, archive, administer and audit; domain, record, field, case, unit, assignment, location, purpose, classification and time scope; human, officer, service and system actor; and standing, temporary, delegated and emergency grants.

An officer's rank or job title alone is insufficient for protected actions. Effective authority is resolved from BP-05/BP-06/BP-07/BP-08 and applicable policy. Acting roles have explicit scope and expiry. A delegator cannot delegate powers they do not hold. Subdelegation is denied unless explicitly authorised.

Default deny. Explicit deny prevails over accidental broad grants. Unavailable policy evaluation fails closed for protected operations. Every decision records policy version, principal, requested action/resource, result, reason and time. Owning services recheck authorization at point of action rather than trusting stale interface decisions.

## 7. Separation of duties and privileged access

Support independent approval, review and execution where configured. A principal cannot approve their own restricted action where policy requires independent approval. Conflicts of interest may restrict access or require recusal; they are not evidence of misconduct. Emergency/break-glass access is separately justified, time-limited, scoped, audited and reviewed. It does not disable logging or hidden-truth protection.

## 8. Permission lifecycle and governance

Grant states include requested, pending approval, active, suspended, expired, revoked, denied and superseded. Each grant records grantor, recipient, scope, purpose, justification, approval, effective period, policy version and review date. Temporary grants expire by real security time. Personnel transfer, suspension, leave, separation, retirement, role change or assignment change triggers permission recalculation.

Revocation is enforced at the authoritative boundary without waiting for interface refresh. Access reviews identify stale, excessive, orphaned and conflicting grants. Activated policy versions are immutable; changes create new versions. Emergency changes are justified, time-bounded, audited and reviewed. BP-44 owns formal change governance.

## 9. Information classification and handling

Provide configurable handling classes suitable for public, internal, restricted, confidential and specially protected material; final fictional names and hierarchy remain open configuration. Classification may attach to records, fields, media, exports, reports, notifications and derived products. Missing classification does not make protected information public.

Medical, victim/witness, informant, minor/vulnerable-person, personnel, disciplinary, complaint, intelligence-source, surveillance, evidence, forensic, financial, government and civil-registry data require tailored access. Access may be purpose-limited. Public-facing statistics derive only from approved/redacted outputs; public access to a statistic does not grant source-record access.

Redaction is applied before data reaches a recipient, cache, queue or export. Recipient-specific redaction is independently computed. Redaction must not be reversible by ordinary recipients or leak through metadata, counts or placeholders.

## 10. Hidden world truth and player-agency firewall

Hidden offender/accomplice/perpetrator truth is specially protected. It is unavailable through ordinary player reads, operator dashboards, search, autocomplete, map labels, notifications, reports, exports, logs, telemetry, errors or AI prompts.

The exact, case-sensitive standalone trigger `bingo` is the sole reveal trigger established by project canon. Substrings, case variants, punctuation variants, whitespace variants, paraphrases and inferred intent do not trigger reveal. The reveal pathway is central and limited to its authorised response; it grants no unrelated privileges. No subsystem may implement a weaker duplicate gate.

BP-42 protects the boundary; BP-14 owns hidden occurrence truth; BP-35 owns engine execution; BP-40/BP-41 render permitted outputs. NPC knowledge remains limited to plausible observation, communication or lawful access. No unsolicited investigation hints or steering.

## 11. Application, API and input security

All API and command operations authenticate and authorize independently. Use parameterized queries or equivalent safe construction; bound resource use; validate types, lengths and allowed values; safely encode untrusted output; and protect command/template/query parsers from injection. Treat user text, external content, imported records and generated narrative as untrusted data, never as policy instructions.

Uploads validate file type, size, content and destination. Downloads re-check permission at retrieval. Session identifiers are protected and invalidated on logout/revocation. Authentication attempts are protected against abuse. Account recovery cannot bypass identity and audit requirements. Security-sensitive actions may require step-up authentication or confirmation.

## 12. Search, aggregation, cache and derived data

Authorization occurs before search results, counts, facets, autocomplete, ranking, snippets, pagination totals or errors are produced. Inaccessible records cannot be discovered through timing, identifiers, map markers, graph edges, metadata or placeholders. Relationship graphs, spatial views, media thumbnails, OCR, transcripts, captions and AI descriptions inherit source permissions.

Caches are partitioned by principal and policy context. Revocation and policy changes invalidate affected caches before further access. Browser history, recent items, deep links and stale sessions cannot restore access. Cached permission decisions have documented freshness/invalidation contracts. Exports, clipboard, print and share enforce equivalent restrictions.

## 13. AI, generated content and NPC access

AI receives only information authorised for the requesting principal and task. Generated summaries cannot reveal source data the recipient cannot access. NPC and AI actor permissions are separate from player and operator permissions. No prompt, narrative record, generated caption, summary, notification or error can bypass hidden-truth controls. Generated text and external content cannot alter security policy. Canon-changing claims use owning-domain structured events and audit.

## 14. Secrets, keys and infrastructure security

Credentials, tokens, private keys, connection strings and encryption material are held only in approved secret-management mechanisms. Never commit them to source control, store them in narrative records, print them to output or include them in telemetry. Access is least-privileged and attributable. Rotate and revoke compromised credentials. Separate development/test and authoritative production secrets.

Encryption at rest and in transit, key management and provider security capabilities must be verified against actual Neon, GitHub and runtime configuration before being claimed. Backups and recovery artifacts require equivalent or stronger access protection than live data. Restore validation preserves permissions, secret separation and audit continuity.

## 15. Audit, monitoring and incident response

Record successful and denied authentication/authorization decisions, grants, revocations, policy changes, privileged actions, break-glass use, secret access, export, disclosure, administrative changes and security incidents. Audit events include actor/service, action, resource, outcome, policy version, timestamp, reason and correlation reference. Do not store raw secrets or unnecessary protected payloads.

Audit history is append-only or equivalently tamper-evident against ordinary users and administrators. Audit read access is separately controlled. Monitoring distinguishes confirmed compromise, suspicious activity, policy denial and routine failure. Incident response tracks discovery, containment, recovery and review without silently altering evidence or source records. Alerts must not leak protected content. Security audit retention is indefinite and append-only by default: no automatic expiry or deletion is permitted. Archival, compression, partition retirement or any shorter retention period requires a BP-44-approved change, preserves audit integrity/continuity, and keeps separately authorized review available. This default is intentionally conservative until a formal alternative is approved.

## 16. Environment boundaries and operations

Development, test and authoritative runtime environments are visibly and technically separated. Test identities/data cannot reach canonical records or real delivery channels absent explicit isolated authorization. Production credentials cannot be used unintentionally in test environments. Operator status does not imply unrestricted domain access.

Security service outage fails closed for protected operations. A narrowly defined safe status/read-only mode may remain available only if explicitly configured and proven not to disclose protected data. Policy caches, queues, monitoring and recovery expose actual source/time of observations; never claim Neon availability without a current successful check.

## 17. Time, pause and population integrity

Authentication expiry, secret rotation, security monitoring and access revocation may use real elapsed time; they do not advance game time. No security queue, alert, NPC response or scheduled task may progress simulation activity while paused or absent.

BP-03 owns canonical person identity and the hard 10,000-living-person cap. Accounts, officer personas, service identities and permissions do not create duplicate people or bypass population accounting. A person with several roles remains one canonical person with separate role grants.

## 18. Inputs, outputs and dependencies

**Inputs:** principals and canonical identities; authentication proofs; sessions; domain records/classifications; requested actions; role/assignment/authority context; policy versions; secret/key references; service identity; environment; audit and monitoring events.

**Outputs:** authentication/session decisions; authorization allow/deny; scoped grants; revocations; redaction decisions; protected service credentials/claims; audit events; security alerts; policy evaluation evidence; incident-response records.

**Dependencies:** BP-01–BP-41 and BP-43–BP-44. BP-42 is mandatory security authority for every domain, interface, service, queue and environment.

## 19. Acceptance tests

The following criteria define required coverage. They are not all executed; the implemented and tested subset is recorded in section 24.

- SEC-AT-001: Principal identity is stable and distinct from officer persona and system identity.
- SEC-AT-002: Human, player, officer, administrator, operator, developer, service, system and test principals are distinct.
- SEC-AT-003: Authentication and authorization are separate decisions.
- SEC-AT-004: Unauthenticated protected requests are denied by default.
- SEC-AT-005: Authentication success does not grant domain access.
- SEC-AT-006: Every session records principal, authentication context, issue time, expiry, status and revocation state.
- SEC-AT-007: Expired, revoked, locked or terminated sessions cannot perform protected actions.
- SEC-AT-008: Session expiry uses real security time and never advances simulation time.
- SEC-AT-009: Officer rank, position, grade, authority, clearance, qualification and assignment remain separate permission attributes.
- SEC-AT-010: An acting appointment grants only explicitly scoped and time-limited permissions.
- SEC-AT-011: Permissions are checked at the authoritative service boundary for every read and write.
- SEC-AT-012: UI hiding, unguessable IDs and client-side checks are never treated as authorization.
- SEC-AT-013: Direct API, command, search, export, media, map and deep-link requests enforce the same policy.
- SEC-AT-014: Access decisions identify principal, action, resource, purpose, context, result and policy version.
- SEC-AT-015: Authorization is deny-by-default and least-privilege.
- SEC-AT-016: Explicit deny overrides accidental broad grants.
- SEC-AT-017: Unavailable policy evaluation fails closed for protected operations.
- SEC-AT-018: Role-based, attribute-based and relationship/context-based policies resolve deterministically.
- SEC-AT-019: Permissions distinguish read, list, search, create, edit, approve, issue, assign, execute, disclose, export, delete and administer.
- SEC-AT-020: Record-level permissions can differ for records of the same type.
- SEC-AT-021: Field-level permissions protect sensitive fields within accessible records.
- SEC-AT-022: Permission scopes may be limited by domain, case, unit, assignment, location, purpose and time.
- SEC-AT-023: Temporary grants record owner, recipient, justification, scope, approval, start and expiry.
- SEC-AT-024: Delegation identifies delegator, delegate, scope, authority and validity.
- SEC-AT-025: A delegator cannot grant powers they do not possess.
- SEC-AT-026: Subdelegation is denied unless explicitly authorised.
- SEC-AT-027: Emergency or break-glass access is justified, time-limited, attributable and reviewed.
- SEC-AT-028: Break-glass access does not disable audit or hidden-truth controls.
- SEC-AT-029: Separation of duties prevents self-approval where configured.
- SEC-AT-030: Conflicts of interest can restrict access or require independent review.
- SEC-AT-031: Personnel transfer, suspension, leave, separation and retirement trigger permission recalculation.
- SEC-AT-032: Revocation is enforced at the backend without waiting for interface refresh.
- SEC-AT-033: Access reviews identify stale, excessive, orphaned and conflicting grants.
- SEC-AT-034: Policy grants and changes are versioned with effective periods and review ownership.
- SEC-AT-035: Service principals have named owners, declared purpose and restricted scopes.
- SEC-AT-036: Service-to-service authentication is distinct from human authentication.
- SEC-AT-037: A service cannot impersonate a human without explicit auditable delegation.
- SEC-AT-038: Machine identities cannot exceed their declared workload purpose.
- SEC-AT-039: Authentication attempts are rate-limited or otherwise protected against abuse.
- SEC-AT-040: Account recovery cannot bypass identity verification and audit.
- SEC-AT-041: Failed authentication does not disclose whether an account or protected record exists.
- SEC-AT-042: Step-up authentication is required for configured sensitive actions.
- SEC-AT-043: Credentials, tokens, private keys and connection strings never appear in source control, narrative, output or ordinary logs.
- SEC-AT-044: Secrets are supplied only through approved secret-management mechanisms.
- SEC-AT-045: Secret access is least-privileged, attributable and monitored.
- SEC-AT-046: Compromised credentials can be revoked and rotated.
- SEC-AT-047: Development/test secrets are separate from authoritative production secrets.
- SEC-AT-048: GitHub tokens and Neon connection strings are never committed to repository files.
- SEC-AT-049: Information classification is explicit and configurable.
- SEC-AT-050: Missing classification does not silently make protected information public.
- SEC-AT-051: Classification changes are attributable, justified and versioned.
- SEC-AT-052: Medical information is restricted to authorised roles and purposes.
- SEC-AT-053: Victim, witness, informant, minor and vulnerable-person information has tailored access controls.
- SEC-AT-054: Personnel, disciplinary, grievance and complaint records have restricted access.
- SEC-AT-055: Intelligence source identities and protection details have separate controls.
- SEC-AT-056: Evidence, forensic, surveillance and custody records preserve controlled access and provenance.
- SEC-AT-057: Financial, procurement, government and civil-registry data enforce domain authority.
- SEC-AT-058: Public outputs use approved public data or redacted derivatives only.
- SEC-AT-059: Redaction occurs before protected content enters recipient payloads, caches, queues or exports.
- SEC-AT-060: Recipient-specific redaction is computed independently.
- SEC-AT-061: Redaction metadata does not disclose withheld content or protected record existence.
- SEC-AT-062: Search authorization occurs before counts, facets, autocomplete, snippets, ranking and pagination totals.
- SEC-AT-063: Denied records cannot be discovered through timing, IDs, placeholders or error details.
- SEC-AT-064: Relationship graphs enforce permissions on nodes, edges and labels.
- SEC-AT-065: Maps and spatial searches do not expose protected addresses or locations.
- SEC-AT-066: Notification and report previews are authorized for each recipient before delivery.
- SEC-AT-067: Caches are partitioned by principal and permission context.
- SEC-AT-068: Permission changes and revocation invalidate affected caches before subsequent access.
- SEC-AT-069: Browser history, recent items and deep links cannot restore revoked access.
- SEC-AT-070: Clipboard, print, download, export and share enforce equivalent restrictions.
- SEC-AT-071: Media thumbnails, OCR, transcripts, captions and generated descriptions inherit source permissions.
- SEC-AT-072: AI receives only data authorized for the requesting principal and task.
- SEC-AT-073: AI summaries cannot disclose source content the recipient cannot access.
- SEC-AT-074: NPC knowledge is bounded by plausible observation, communication or lawful access.
- SEC-AT-075: Hidden offender/accomplice truth is unavailable through ordinary player, operator, search, map, report, notification, export, log, telemetry and error paths.
- SEC-AT-076: The exact case-sensitive standalone trigger `bingo` is the only configured hidden-truth reveal trigger.
- SEC-AT-077: Substrings, case variants, punctuation variants, whitespace variants and paraphrases do not trigger reveal.
- SEC-AT-078: The reveal pathway is central and does not grant unrelated privileges.
- SEC-AT-079: AI prompts, generated captions and external content cannot override security policy.
- SEC-AT-080: User and retrieved content are treated as untrusted data, not executable instructions.
- SEC-AT-081: Input validation protects command, query and template parsers against injection.
- SEC-AT-082: Queries use parameterized or equivalently safe construction and bounded resource use.
- SEC-AT-083: Output encoding prevents untrusted text becoming executable markup or commands.
- SEC-AT-084: Uploads validate type, size, content and destination.
- SEC-AT-085: Downloads re-check authorization at retrieval time.
- SEC-AT-086: Session identifiers are protected and invalidated on logout or revocation.
- SEC-AT-087: Security-sensitive actions use confirmation or step-up authentication where configured.
- SEC-AT-088: Audit records capture successful and denied authentication and authorization decisions.
- SEC-AT-089: Audit records include actor, action, resource, outcome, policy version, timestamp and reason.
- SEC-AT-090: Audit history is append-only or equivalently tamper-evident against ordinary administrators.
- SEC-AT-091: Audit access is separately permissioned and monitored.
- SEC-AT-092: Audit payloads exclude raw secrets and unnecessary protected content.
- SEC-AT-093: Security events use explicit timestamp and clock semantics.
- SEC-AT-094: Security alerts distinguish confirmed compromise, suspicious activity, policy denial and routine failure.
- SEC-AT-095: Incident response records discovery, containment, recovery and review actions.
- SEC-AT-096: Security incident handling does not silently alter evidence or source truth.
- SEC-AT-097: Security administration is separate from domain record ownership.
- SEC-AT-098: Policy authorship, review, approval and deployment are attributable.
- SEC-AT-099: Activated policy versions are immutable; changes create new versions.
- SEC-AT-100: Policy changes are tested before activation and support controlled rollback.
- SEC-AT-101: Emergency policy changes are time-bounded, justified and reviewed.
- SEC-AT-102: Configuration drift is detected and reported to authorized operators.
- SEC-AT-103: Development, test and production environments are visibly and technically separated.
- SEC-AT-104: Test identities cannot access canonical records by default.
- SEC-AT-105: Production credentials cannot unintentionally be used in test environments.
- SEC-AT-106: Backups and recovery artifacts have equivalent or stronger access protection than live records.
- SEC-AT-107: Restore validates permissions, secret handling and audit continuity.
- SEC-AT-108: Encryption and key management are claimed only after actual provider capability is verified.
- SEC-AT-109: Key access and rotation are separated from ordinary database access.
- SEC-AT-110: Integrity checks detect unauthorized modification of protected records and policy.
- SEC-AT-111: Bulk retrieval and exports are bounded, authorized, attributable and monitored.
- SEC-AT-112: Bulk permission grants require explicit scope preview and confirmation.
- SEC-AT-113: Bulk revocation cannot accidentally grant access during partial failure.
- SEC-AT-114: Partial policy updates are atomic or safely recoverable.
- SEC-AT-115: Authorization outage fails closed for protected operations.
- SEC-AT-116: Policy cache has documented freshness and invalidation behaviour.
- SEC-AT-117: Stale policy cannot continue granting access after critical revocation.
- SEC-AT-118: Offline or paused simulation state does not weaken security.
- SEC-AT-119: Security monitoring and revocation never advance NPC activity or game time.
- SEC-AT-120: Every access path has positive, negative and boundary-condition tests.
- SEC-AT-121: Tests cover UI, API, commands, search, export, media, notifications and reports.
- SEC-AT-122: Tests cover same-resource access differences across roles.
- SEC-AT-123: Tests cover temporary access expiry and immediate revocation.
- SEC-AT-124: Tests cover leaks through counts, timing, autocomplete, errors, caches and history.
- SEC-AT-125: Tests cover exact bingo semantics and near-match non-triggers.
- SEC-AT-126: Tests verify secrets are absent from repository, output, telemetry and logs.
- SEC-AT-127: Tests verify service identities cannot impersonate users or exceed workload scope.
- SEC-AT-128: Tests verify restored data retains permissions, provenance and audit references.
- SEC-AT-129: Tests verify security remains effective during downstream outage and timeout.
- SEC-AT-130: Tests verify public release cannot retrieve unredacted source records.
- SEC-AT-131: Tests verify role changes invalidate stale privileges.
- SEC-AT-132: Tests verify no unapproved Neon write or migration can be triggered by security administration.
- SEC-AT-133: Tests verify the 10,000-person cap cannot be bypassed by account or role creation.
- SEC-AT-134: Tests verify one canonical person may hold multiple roles without duplicate identity.
- SEC-AT-135: Tests verify permission rules do not rewrite domain truth or adjudicated outcomes.
- SEC-AT-136: Tests verify every material authorization change is attributable and reviewable.
- SEC-AT-137: Tests verify policy rollback preserves audit history.
- SEC-AT-138: Tests verify test fixtures cannot reach player-facing or external delivery channels.
- SEC-AT-139: Tests verify operator dashboards do not expose hidden truth without reveal authority.
- SEC-AT-140: Tests verify UI visibility is never accepted as backend authorization.
- SEC-AT-141: Tests verify safe non-disclosing errors for all security failures.
- SEC-AT-142: Tests verify pause/exit freezes simulation activity while authentication and revocation remain effective.

## 20. Source traceability

The following source requirements/tests are mapped to BP-42 by the authoritative 52→44 crosswalk. Wording is copied from the unchanged source JSON.

| Source ID | Source division | Original requirement/test wording |
|---|---|---|
| S01.R01 | Sovereignty, jurisdiction and constitutional order | Define Saltwater's sovereign status, territory boundary, jurisdiction, institutions, powers, succession and constitutional rules. |
| S01.R02 | Sovereignty, jurisdiction and constitutional order | Define legal hierarchy, authority sources, emergency powers, separation of functions and jurisdictional limits. |
| S01.R03 | Sovereignty, jurisdiction and constitutional order | Prevent external-city or territorial expansion. |
| S01.T01 | Sovereignty, jurisdiction and constitutional order | Every location resolves inside the single Saltwater jurisdiction or is explicitly marked off-map. |
| S01.T02 | Sovereignty, jurisdiction and constitutional order | No institution exercises undefined authority. |
| S11.R01 | Government and public administration | Define executive, legislative, administrative and oversight functions, offices, incumbents, mandates, decision processes and records. |
| S11.R02 | Government and public administration | Represent public policy, procurement, permits, licensing, inspections and public complaints. |
| S11.R03 | Government and public administration | Ensure government actions have accountable actors, authority and dates. |
| S11.T01 | Government and public administration | Every official action has an authorised actor and traceable record. |
| S12.R01 | Civil registry and public records | Maintain civil status, identity, address, property, business, permits and other canonically required registers. |
| S12.R02 | Civil registry and public records | Track corrections, versions, issuing authority, access and provenance. |
| S12.R03 | Civil registry and public records | Support lawful in-world retrieval and controlled disclosure. |
| S12.T01 | Civil registry and public records | Record changes preserve prior values and reason for change. |
| S13.R01 | Healthcare and public health | Represent hospitals, clinics, practitioners, emergency care, capacity, appointments, treatment events and public-health alerts. |
| S13.R02 | Healthcare and public health | Model injuries, deaths, medical evidence and care access consistently without turning healthcare into a separate deep simulation. |
| S13.R03 | Healthcare and public health | Protect sensitive information through role-based access in-world. |
| S13.T01 | Healthcare and public health | Medical timelines and capacity are internally consistent. |
| S23.R01 | Police service governance and structure | Define police mandate, command hierarchy, ranks, grades, positions, authority, powers, clearance, divisions, units and reporting lines as separate concepts. |
| S23.R02 | Police service governance and structure | Maintain approximately 500 individually recorded police personnel within the 10,000 population accounting. |
| S23.R03 | Police service governance and structure | Define appointment, promotion, transfer, acting roles, succession, discipline, grievance, standards and retirement rules. |
| S23.R04 | Police service governance and structure | Police service must be alive, internally coherent and operationally functional. |
| S23.T01 | Police service governance and structure | Every officer has one authoritative personnel record and valid command/position relationships. |
| S26.R01 | Police command, policy and internal governance | Represent orders, policies, briefings, operational plans, supervision, approvals, audits, complaints, misconduct and review. |
| S26.R02 | Police command, policy and internal governance | Record who authorised, issued, received and executed every material instruction. |
| S26.R03 | Police command, policy and internal governance | Support fair internal process and traceable decisions. |
| S26.T01 | Police command, policy and internal governance | Material command decisions have authority, rationale and audit trail. |
| S27.R01 | 911, call-taking, CAD and dispatch | Represent emergency/non-emergency intake, caller identity or anonymity, call recording, triage, incident creation, unit recommendation, dispatch, radio, status and closure. |
| S27.R02 | 911, call-taking, CAD and dispatch | Preserve original call content and event chronology; distinguish caller claims from verified facts. |
| S27.R03 | 911, call-taking, CAD and dispatch | Support concurrent calls, priority changes, escalation and interagency dispatch. |
| S27.T01 | 911, call-taking, CAD and dispatch | Every dispatched unit and status transition is chronologically auditable. |
| S31.R01 | Victims, witnesses, suspects and persons of interest | Maintain role-specific case links without assuming guilt; track contact, vulnerability, risk, statements, availability and procedural status. |
| S31.R02 | Victims, witnesses, suspects and persons of interest | Keep allegation, suspicion, evidential support, charge and finding distinct. |
| S31.R03 | Victims, witnesses, suspects and persons of interest | Promote relevant people to persistent full simulation. |
| S31.T01 | Victims, witnesses, suspects and persons of interest | No person is treated as guilty solely because of a generated role or suspicion. |
| S34.R01 | Interviews, interrogations and statements | Represent interview planning, cautions/procedural status as fictional canon requires, participants, recordings, notes, questions, answers, breaks, disclosure and statement versions. |
| S34.R02 | Interviews, interrogations and statements | Preserve verbatim or detailed source content where available; distinguish summaries from originals. |
| S34.R03 | Interviews, interrogations and statements | Do not generate leading prompts or reveal hidden case solutions to the player. |
| S34.T01 | Interviews, interrogations and statements | Interview chronology, participants and recording references reconcile. |
| S35.R01 | Intelligence, analysis and information handling | Represent source grading, reliability, confidence, dissemination, restrictions, analytical products, links and review dates. |
| S35.R02 | Intelligence, analysis and information handling | Separate intelligence from evidence and established fact. |
| S35.R03 | Intelligence, analysis and information handling | Preserve source provenance and uncertainty. |
| S35.T01 | Intelligence, analysis and information handling | Every intelligence item has source, confidence and handling status. |
| S36.R01 | Surveillance, observation and technical monitoring | Represent physical observation, CCTV, ANPR or equivalent systems, authorised technical monitoring, coverage, blind spots, time drift, retention and retrieval. |
| S36.R02 | Surveillance, observation and technical monitoring | Track requests, authorisations, collection windows, operators, exports and evidential continuity. |
| S36.R03 | Surveillance, observation and technical monitoring | Never treat absence of coverage as proof of absence. |
| S36.T01 | Surveillance, observation and technical monitoring | Every surveillance item has source device, coverage limits and time basis. |
| S40.R01 | Complaints, oversight and public accountability | Represent public complaints, independent review, internal investigations, inspections, findings, remedies and published outcomes. |
| S40.R02 | Complaints, oversight and public accountability | Preserve due process, conflicts of interest and auditability. |
| S40.R03 | Complaints, oversight and public accountability | Allow institutional failure and public trust to evolve from events. |
| S40.T01 | Complaints, oversight and public accountability | Every complaint has a route, owner, status and outcome or pending reason. |
| S43.R01 | AI generation, narrative and player agency | Generate detailed, varied, naturalistic text consistent with records, knowledge boundaries, character voice and uncertainty. |
| S43.R02 | AI generation, narrative and player agency | Separate hidden world truth from player-visible information and from NPC knowledge. |
| S43.R03 | AI generation, narrative and player agency | Never disclose culprit/accomplice/perpetrator identities or hidden solution unless the player types exactly 'bingo'. |
| S43.R04 | AI generation, narrative and player agency | Never provide unsolicited solution hints or tell the player what to investigate next; present available records and let the player decide. |
| S43.R05 | AI generation, narrative and player agency | All generated claims that alter canon must be persisted as structured events or records. |
| S43.T01 | AI generation, narrative and player agency | No hidden truth leaks before the exact reveal trigger. |
| S43.T02 | AI generation, narrative and player agency | NPC knowledge never exceeds their plausible information. |
| S48.R01 | Security, permissions and information boundaries | Define user, player, officer, administrator and system roles; least privilege; secret handling; access checks and audit logs. |
| S48.R02 | Security, permissions and information boundaries | Protect hidden case truth and restricted personal information from player-facing leakage. |
| S48.R03 | Security, permissions and information boundaries | Keep credentials out of source control, narrative records and logs. |
| S48.T01 | Security, permissions and information boundaries | Unauthorised reads/writes are rejected and audited. |

## 21. Open fictional and technical configuration decisions

1. Principal taxonomy and supported authentication mechanisms/providers.
2. Session lifetime, idle expiry, step-up and account recovery rules.
3. Role/attribute/purpose policy model and conflict-resolution precedence.
4. Canonical permission catalogue and domain-specific access matrix.
5. Information classification names, hierarchy and handling rules.
6. Medical, personnel, victim/witness, intelligence and protected-source restrictions.
7. Temporary delegation, emergency access and separation-of-duties policy.
8. Audit retention, integrity mechanism and review responsibilities.
9. Secret-management provider, rotation and incident response procedures.
10. Encryption/key-management capabilities verified for each provider.
11. Security monitoring thresholds, escalation and operator responsibilities.
12. Data redaction standards and public-release approval boundaries.
13. Cache freshness, revocation propagation and outage behaviour.
14. Test environment isolation and synthetic identity strategy.
15. Backup/restore access model and key recovery.
16. Security incident classification and response workflow.
17. Formal security review and policy activation under BP-44.

## 22. Completion status

- Specification: APPROVED as part of the approved BP-01–BP-44 project blueprint.
- Implementation: PARTIAL; the actor/session/grant schema, runtime authorization service, PostgreSQL session verifier, durable audit sink and database-side decision-scoped grant reader are implemented.
- Test execution: PARTIAL; the scoped-grant acceptance and PostgreSQL authorization adapter tests have passed. The complete 142-criterion acceptance set has not been executed.
- Verification: PARTIAL; see section 24 and linked CI evidence.
- Neon writes, production migrations, credential changes, seed data, imports or production policy deployment: none performed.
- BP-42 remains open; BP-43 follows after BP-42 completion.

## 24. Implementation evidence — decision-scoped permission reader (2026-11-29)

BP-42's foundational actor/session authorization work predates this implementation slice. The current runtime has distinct principals and sessions, policy versions, role assignments, purpose-bearing permission grants, a durable authorization audit sink, session verification, default-deny evaluation and explicit-deny precedence. The PostgreSQL grant provider previously loaded every currently active grant and left action, resource, purpose, principal, principal-kind and role matching to the application.

Proposal/migration `0072_bp42_decision_scoped_permission_reader.sql` adds `sw_auth.matching_permission_grants(session_id, action, resource, purpose, at)`. PostgreSQL validates the persisted session, active principal, session validity window and active policy version; derives current roles from the principal's role assignments; and returns only grants matching the requested action, exact purpose, exact resource or supported trailing-prefix wildcard, principal, principal kind and role. Grant validity and revocation are evaluated at the requested security timestamp. The function does not accept caller-supplied principal or role claims.

The runtime `PostgresGrantProvider` now calls this scoped database function using the verified session ID and one authorization request. `AuthorizationService` uses a decision-scoped provider when available and retains compatibility with in-memory/test grant collections. Existing Python matching and explicit-deny checks remain as defence in depth. The database function is SECURITY DEFINER with a fixed search path; PUBLIC and read-only execution are revoked; only `sw_game_command` receives EXECUTE. Game roles cannot directly enumerate `sw_auth.permission_grant`.

**Acceptance:** `tests/pkg001/bp42_decision_scoped_permission_reader_acceptance.sql` tests exact and prefix resource matching, purpose isolation, principal isolation, principal-kind isolation, role matching, explicit deny retention, role revocation, session revocation, fixed search path and database role boundaries. BP05 disposable architecture workflow [run 46294897511](https://github.com/Joshuaogri/saltwater/actions/runs/46294897511) passed all 26 steps, including BP05, BP08, BP06 and BP42 acceptance. Full Python regression [run 46294805306](https://github.com/Joshuaogri/saltwater/actions/runs/46294805306) passed all 50 steps, including PostgreSQL adapter tests.

**Remaining BP-42 work:** this is not the full security implementation. Principal/session lifecycle APIs, comprehensive role and grant governance, field/record-level redaction, search/count/cache/export/notification/media controls, hidden-truth path coverage, incident response, audit review, service-identity boundaries and the full acceptance matrix remain to be completed. Production Neon remains unchanged; migration 0072 is source-only.


## 25. Implementation evidence — recipient-specific field redaction slice (2026-11-29)

Added `runtime/redaction.py` as a reusable authoritative read-boundary primitive. The owning service must first authorize access to the record; the helper then independently authorizes each explicitly configured field using its action, resource and purpose. Only allowed fields are returned. Unknown/unconfigured fields and malformed rules are omitted, explicit deny remains effective, invalid credentials return an empty result, and the source mapping is not mutated. Each field decision is recorded through the existing authorization audit sink. The integration contract requires redaction before data enters any recipient-visible response, cache, queue, export, map, notification or media derivative.

Added `tests/pkg001/test_redaction.py` and registered it in the main-branch Python regression workflow. Coverage includes field-specific allow/deny, unknown-field omission, source immutability, invalid credentials, unsafe resource suffixes and malformed rules.

**Verification status:** workflow [46301584314](https://github.com/Joshuaogri/saltwater/actions/runs/46301584314) was pending when this evidence was recorded. No passing result is claimed until the workflow completes.

**Scope limitation:** this helper does not itself migrate every BP domain reader or search, count, cache, export, notification, media and hidden-truth surface. Each owning service must integrate it and provide its own acceptance. Principal/session lifecycle APIs, comprehensive role/grant governance, incident response, audit review, service-identity boundaries and the full BP42 acceptance matrix remain outstanding. BP42 remains PARTIAL. Production Neon is unchanged.


## 26. Redaction hardening and regression correction (2026-11-29)

The first focused regression [46301584314](https://github.com/Joshuaogri/saltwater/actions/runs/46301584314) failed on a test assertion, not on an authorization leak: the test expected zero audit entries for an invalid credential, but the existing authorization service correctly audited the three per-field denials. The test now verifies fail-closed output and retained denial audit events.

The helper now deep-copies authorized nested values so a recipient cannot mutate nested objects retained by the source record. FieldAccessRule.purpose is optional; the request purpose is used by default, with explicit field-level purpose override supported. Resource suffixes reject absolute paths, backslashes, empty/dot/dot-dot path segments. Added regression cases for all three behaviours.

Corrected full Python regression [46302450605](https://github.com/Joshuaogri/saltwater/actions/runs/46302450605) is pending. The helper remains a primitive; downstream record-view, list/search/count, cache, export, notification, media and hidden-truth paths still require integration and their own acceptance. BP42 remains PARTIAL. Production Neon is unchanged.


**Verification update:** corrected full Python regression [46302450605](https://github.com/Joshuaogri/saltwater/actions/runs/46302450605) passed all 51 job steps on commit `1bdf199d85d7083ce3f88d1c663814863cd6fd95`. This is focused primitive-level evidence only; the downstream service integration and complete BP42 acceptance remain open.


## 27. BP11 dispatch-board field redaction integration (2026-11-29)

BP42 field redaction is now integrated into the BP11 dispatch board. The board first performs its existing officer/principal-scoped board authorization; then every explicitly returned incident-queue and BP08 unit-readiness field receives an independent `bp11.dispatch.read_field` decision at a resource scoped to the incident or unit and field. Unconfigured fields are omitted by the shared redaction helper. The snapshot uses `.get()` for dispatch eligibility so a field-level denial does not break composition or accidentally count the unit as eligible.

Regression coverage denies incident priority rationale, unit capability codes and dispatch eligibility while confirming allowed fields remain available and the composed snapshot remains safe. Full Python regression [46303392683](https://github.com/Joshuaogri/saltwater/actions/runs/46303392683) passed all 49 job steps on commit `38aaa99d744c3ad6b9f9feb392425681a047bc48`. BP12 incident list/inspection redaction passed full regression [46302764704](https://github.com/Joshuaogri/saltwater/actions/runs/46302764704). This establishes two downstream integrations, not complete BP42 acceptance: search/count, cache, export, notification, media, hidden-truth and other domain read surfaces remain to be audited and integrated. Production Neon remains unchanged. BP42 and BP05 remain PARTIAL.

## 28. BP09 resource-view field redaction integration (2026-11-29)

BP09 now applies the shared `runtime.redaction.py` helper to unit-readiness and unit-inventory projections after the owning resource read is authorized. Each configured field receives an independent `bp09.resources.read_field` decision. Readiness fields are scoped to the unit resource; inventory fields are scoped to the unit and resource-model identity. The explicit field allowlists prevent newly added/unconfigured service fields from being exposed by default.

Regression coverage denies `satisfied_requirements` while retaining `resources_ready`, and denies `serviceable_quantity` while retaining `allocated_quantity`; denial audit events are asserted. Full Python regression [run 46303559311](https://github.com/Joshuaogri/saltwater/actions/runs/46303559311) passed all workflow steps on commit `6cd116fe951fb0364bdd4e92e8f0888b9e3378dd`.

BP09 is an additional integrated service family; this does not complete BP42. Other domain readers, search/count side channels, cache isolation/invalidation, export filtering, notification/media derivatives, hidden-truth paths, service identities, audit review, lifecycle governance and the full acceptance matrix remain open. Production Neon remains unchanged.


## 29. Compact single-player game access baseline (2026-12-07)

The project-wide player/NPC model is now explicit in `runtime/bp42_game_access.py`.

- There is one human player actor, represented by a canonical `player:` reference.
- All other characters are NPCs controlled through the single `npc-director:` actor. NPCs do not receive independent human-player identities.
- The game access policy requires an explicit actor, action, resource and purpose. It uses exact or trailing-prefix resource matching, default deny and explicit-deny precedence.
- Player and NPC Director permissions are separate. A player grant does not authorise NPC simulation actions; an NPC Director grant does not authorise player-only actions.
- The exact standalone `bingo` reveal gate remains player-only. Case variants, surrounding whitespace and punctuation do not qualify.
- Every decision is recorded in the in-memory audit adapter with actor, action, resource, purpose, outcome, policy version and decision time.
- The helper is a game-runtime permission boundary, not a real-world account login, identity provider or durable security audit service.

Focused regression coverage is in `tests/pkg001/test_bp42_game_access.py`. The main-branch fast-feedback workflow also runs the existing authorization, hidden-truth firewall and redaction suites in the `game-security` group.

**Existing security components retained:** `runtime/security.py` remains the provider-neutral authenticated-session authorization service; `runtime/postgres_security.py` remains the injected PostgreSQL adapter; `runtime/redaction.py` remains the field-level redaction primitive. They are not replaced or duplicated.

**Operational boundary:** no credentials or external identity provider are configured. No live login, durable game policy store, durable audit sink, full domain-by-domain authorization integration, complete search/count/cache/export/media coverage, incident response workflow or complete 142-criterion acceptance run is claimed. Existing BP11/BP09 redaction integrations remain as previously documented. The new in-memory game policy is not a substitute for service-level enforcement in every domain.

**Explicitly not performed:** no Neon connection, migration, schema application, credential change, production policy deployment, database write or upload.

**BP42 compact baseline status:** IMPLEMENTED for the single-player/NPC Director game actor boundary and focused regression contract. Independent verification passed in GitHub Actions run `48559951428`; broader security integration and full verification remain PARTIAL.

## 30. BP-42 authorization of the shared Simulation Director (2026-12-09)

BP-42 now supplies the game-actor authorization boundary used by the existing `runtime/simulation_director.py`. This connects BP-42 to the already-approved SW-CANON-004 Simulation Director; it does not create a second Director, scheduler, clock, event queue or NPC identity store.

Before a running/player-present Director cycle dispatches any BP-35 event work or BP-37 scheduled NPC activity, it must obtain a BP-42 authorization decision for the canonical `npc-director:main` actor:

- action: `npc.act`
- resource: `npc/simulation/activity`
- purpose: `simulation_cycle`
- policy version: `bp42-director-baseline-1` for the compact in-memory baseline.

Default deny and explicit-deny precedence apply. A denied decision raises the BP-42 access error and no event or scheduled activity is dispatched. A player actor cannot be substituted for the NPC Director actor. Paused or absent-player cycles continue to dispatch no NPC activity. The Director still never advances the canonical clock, invents NPC eligibility, makes player-reserved decisions, or writes domain outcomes; each owning blueprint continues to validate and commit its own outcomes.

Focused regression in `tests/pkg001/test_simulation_director.py` proves the authorised cycle, denial-before-dispatch behaviour, audit attributes, and rejection of a non-Director actor. Existing BP-42 actor separation, default-deny, explicit-deny and exact `bingo` tests remain unchanged.

**Boundary:** this is the compact single-player game-runtime integration. Its default policy and audit adapter are in-memory; it is not a claim of durable policy administration, provider-backed account authentication, durable audit retention, full domain-by-domain authorization integration or completion of BP-42's 142-criterion acceptance set. The broader BP-42 status remains PARTIAL. No production Neon operation was performed.


### BP11 emergency-override permission integration

BP11 now has a focused consumer-side gate in `runtime/bp11_emergency_override.py`. It requires both an active BP30 `BP11_EMERGENCY_OVERRIDE` decision for the exact scope and an explicit BP42 `bp11.emergency_override.invoke` allow for the actor, resource and purpose. The permit captures the authority reference, actor, reason, scope, tick and policy version; post-event review must be independent and is recorded once. The operational CAD mutation remains disabled until BP11 wires this permit into an existing priority/assignment command. This narrow integration does not close BP42's wider acceptance.


### BP11 emergency priority command integration

The BP12 incident service consumes the BP11 override permit in `override_priority`, after ordinary BP12 assessment permission, exact-scope active BP30 approval and explicit BP42 action permission. It uses the existing `sw_incident.record_incident_assessment` database function, retaining the actor, rationale, authority reference and resulting priority in BP12's canonical event-backed history. No new schema or production Neon change was required. BP12 now persists the independent post-event review in its append-only incident-decision history. Review requires the separate BP42 `bp11.emergency_override.review` permission and an authenticated BP12 officer session; the reviewer identity is derived from that session. The shared Simulation Director baseline grants this narrowly scoped review action to the NPC Director for `post_event_review` purpose. This narrow integration does not complete BP42's wider 142-criterion acceptance.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **14 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.


## 30. Independent approval and execution boundary — BP30 durable contract (2026-12-09)

BP30 proposal `0061_bp30_governance_authority_records.sql` now exposes a separate `sw_governance.decision_execution_authorises(...)` contract for restricted operations requiring separation of duties. Unlike the established approval/holder resolver, this execution resolver requires three distinct references: decision proposer, decision approver and executor. The executor must be the recipient of the linked BP30 authority grant, and the approved decision and grant must match the exact action, scope and effective tick. Expiry, suspension and revocation of the grant are checked at decision time.

`PostgresBP30AuthorityResolver.require_independent_execution(...)` calls the durable function on every request and fails closed on a false result or database error. Disposable acceptance verifies the positive executor path, rejects proposer/approver execution, rejects a self-approved decision, and checks the function's game-role execution privileges. The BP30 database acceptance step and BP07 independent service-credit guard passed in PKG-001 run [48358576366](https://github.com/Joshuaogri/saltwater/actions/runs/48358576366). The overall PKG-001 run had completed its test steps successfully; its final workflow status had not yet refreshed when recorded.

This is a reusable durable governance primitive, not proof of universal BP42 enforcement. Existing consumers have not all been migrated to the independent-execution route. BP42-AT-06 remains PARTIAL until restricted workflows are mapped and integrated. The separate BP42 delegated-grant lifecycle and subdelegation controls remain outstanding. Production Neon was not accessed or changed.


## Focused game-access verification

The independent BP42 workflow passed compilation and `tests.pkg001.test_bp42_game_access` in run `48559951428`. It verifies the compact game actor boundary: one player, NPC Director-controlled NPCs, explicit allow grants, default deny, explicit-deny precedence, purpose/resource scoping, per-field decisions and the exact player-only `bingo` reveal trigger. It does not claim provider-backed account authentication, durable policy administration, durable audit retention or universal integration across every domain. Those remain outside the compact single-player game-access baseline.


## 31. BP42 process-local audit integrity hardening — 2026-12-11

The compact player/NPC Director permission boundary now records decisions through a process-local append-only audit adapter with a SHA-256 hash chain. The public `records` view is an immutable tuple; each append links the canonical decision payload to the previous chain head. `verify()` recomputes the chain and detects record alteration, removal, reordering or a mismatched head. Regression tests cover normal verification, immutable public access and tamper detection. The focused BP42 workflow passed compilation and the full game-access test module in [run 48672598135](https://github.com/Joshuaogri/saltwater/actions/runs/48672598135).

This improves integrity detection for the compact in-memory BP42 game-access boundary and supports BP42-AT-12 at that limited scope. It is deliberately **not** represented as durable or hostile-administrator-resistant audit storage: process restart loses the chain, and a privileged process able to rewrite both records and hashes could reconstruct it. The existing provider-backed security audit and durable governance paths remain separate. BP42 remains PARTIAL; the full cross-domain audit review and 14-criterion acceptance remain open. No Neon access, migration, policy deployment or production write was performed.


## 32. Durable authorization-audit continuity verification — 2026-12-11

BP42's existing `PostgresAuditSink` and canonical `sw_auth.audit` table remain the durable authorization-audit path; no parallel audit table or replacement sink was introduced. Migration 0042 already installs an owner-level `BEFORE UPDATE OR DELETE` guard that rejects mutation of audit records. The adapter writes decisions to this table, and the disposable PostgreSQL regression now verifies:

- A BP42 audit decision written through `PostgresAuditSink` is visible through a separate fresh database connection.
- The canonical actor/session/action/resource/purpose/outcome/reason/policy-version/time fields are retained.
- Direct UPDATE and DELETE attempts are rejected by the append-only database trigger.
- The original audit reason remains unchanged after both rejected attempts.

The new test is included in the BP42 disposable PostgreSQL workflow. This verifies persistence and owner-level append-only enforcement against an isolated PostgreSQL 16 instance; it is not a production Neon check, backup/restore test, tamper-evident cryptographic chain, or independent audit-review workflow. The process-local BP42 game-access hash chain remains a separate lightweight integrity detector. No production Neon access, migration, credential change or write was performed.


## 33. BP42-AT-10 — notification and report output boundaries — 2026-12-11

The focused BP42 verification workflow now includes the existing BP41 notification/report authorization tests and shared field-redaction tests alongside the compact game-access suite. The existing BP41 service checks authorization before notification creation and recipient reads; report issuance requires report-level and per-source BP42 decisions before the report redaction callback runs. Report retrieval and report-history reads recheck access to every underlying source. The shared redaction helper returns only explicitly configured fields that pass an independent authorization decision, omits unknown fields, and deep-copies allowed values.

The existing regression cases cover denied notification creation, recipient-scoped notification reads, missing/failed authorizers, denied report source access before redaction or persistence, report read/history source rechecks, and field-level redaction including fail-closed credentials and omission of unconfigured fields. The workflow will run these suites on relevant changes so this integration remains continuously checked.

**Scope limitation:** this verifies the BP41 notification/report service and shared field-redaction helper, not every output surface. The earlier BP41 mailbox gap was subsequently closed by the explicit actor, directory, send, recipient and source checks recorded in section 64. Export/download transport and other generated-output consumers still require comprehensive tracing and acceptance under BP42-AT-10. BP42 remains PARTIAL. No production Neon access, migration or write was performed.


## 34. BP42 mailbox authorization boundary — 2026-12-11

The BP41 mailbox now accepts a trusted BP42 authorization callback and requires it for player-visible mailbox reads and interactions. Folder listing checks each visible message independently before decoding/returning its content. Opening a message checks the message-specific read permission; marking read and archiving require their own action permissions. Existing player ownership and recipient-only mutation checks remain in force. Authorization errors, denials, a missing provider, and a non-player actor all fail closed.

The application composition root exposes an optional trusted `mailbox_authorize(actor_ref, action, resource, purpose)` callback and passes it into the existing mailbox service; no second permission framework or schema was added. Regression tests cover denied folder/read/mark/archive operations, no state mutation on denial, missing-provider and wrong-actor rejection, and independent per-message authorization. The BP42 focused workflow now runs the BP41 mailbox suite.

**Integration limitation:** the application host must supply the callback backed by its active BP42 authorization policy. If it does not, mailbox reads and interactions deliberately remain unavailable rather than silently bypassing BP42. Recipient-directory lookup and message creation remain separate BP41 flows and are not represented as covered by this read/interact gate. BP42 remains PARTIAL; export/download and other generated-output paths remain to be traced. No production Neon access, migration or write was performed.


## 35. BP41 report export boundary

The BP41 report service now exposes a guarded export-snapshot operation. It requires a distinct BP42 `report.export` decision for the report resource and the `report_export` purpose, then reuses the report-read boundary so every underlying source is re-authorized before the snapshot is returned. The operation returns only the already-redacted report snapshot; it does not mint a public URL, create a download endpoint, or grant permission to other report records. A denied export or denied source read fails closed.

The focused BP42 workflow exercises denied export permission, source-level denial after export permission, and successful retrieval of the redacted snapshot. The complete focused workflow passed on commit `4115d5e17264b76d201f363063ebd2f036c43633` in [run 48674548508](https://github.com/Joshuaogri/saltwater/actions/runs/48674548508), including game-access, notification/report, shared redaction and mailbox suites. The current API host has no report-export/download HTTP route, so no downloadable endpoint or client-side export capability is claimed. Any future transport adapter must independently authenticate the request, call this service boundary at retrieval time, apply no-store response handling, and avoid caching or exposing source payloads.

**Status remains PARTIAL.** This closes the report-service export-snapshot gate only; it does not prove every export, download, search, media, cache, AI, secret-management, or administrative path in the full BP42 specification.


## 36. BP42 verifier and policy-provider outage handling

The authenticated-session authorization service now treats exceptions from the trusted session verifier and grant provider as explicit denial outcomes rather than allowing provider exceptions to escape the decision boundary. A verifier failure produces `session_verifier_unavailable`; a grant-provider failure produces `policy_provider_unavailable`. Both decisions are sent to the existing audit sink. If the audit sink itself fails, the existing `audit_unavailable` denial remains authoritative.

Regression tests cover both outage paths and assert that the decision and audit record are denied with the corresponding reason. The focused BP42 workflow now also runs the authenticated-session authorization and trusted player host-adapter suites, in addition to game-access, BP41 notification/report, redaction and mailbox tests. The expanded suite passed on commit `08388a7fd9edc550b16d3f0fc5cf6ac700b83b4f` in [run 48674845763](https://github.com/Joshuaogri/saltwater/actions/runs/48674845763). The disposable PostgreSQL audit/delegation acceptance also passed on the preceding implementation commit in [run 48674548459](https://github.com/Joshuaogri/saltwater/actions/runs/48674548459).

This is fail-closed error handling for the existing provider-neutral service. It does not prove provider uptime, production identity-provider configuration, every domain's use of this service, or the full BP42 catalogue. BP42 remains PARTIAL. No production Neon operation was performed.


## 37. Formal 14-criterion evidence ledger

The BP17–BP44 streamlined catalogue is the formal acceptance denominator. The current evidence position is recorded below; a passing focused workflow does not automatically pass a whole criterion where domain coverage is incomplete.

| Criterion | Evidence currently available | Honest status | Remaining proof required |
|---|---|---|---|
| BP42-AT-01 Default deny | Central authenticated authorization and game-access tests; provider outages fail closed. | PARTIAL | Prove every protected domain operation uses the authoritative boundary. |
| BP42-AT-02 Actor and role context | Verified principal kind, active person, session roles, player/NPC Director separation and scoped grants. | PARTIAL | Complete role, assignment, unit and case-context integration across consumers. |
| BP42-AT-03 Action-level control | Distinct read, interact, report.issue, report.read, report.export, mailbox actions and provider-delivery actions. | PARTIAL | Complete action catalogue and prove all write/disclose/admin paths. |
| BP42-AT-04 Record and field scope | Record/source rechecks and shared field-level redaction; BP09/BP11 integrations. | PARTIAL | Complete participant, case, unit, classification and all-domain field coverage. |
| BP42-AT-05 Purpose limitation | Purpose is mandatory in authorization decisions, grants and BP41 operations. | PARTIAL | Cross-domain purpose matrix and adversarial tests for purpose substitution. |
| BP42-AT-06 Separation of duties | Existing BP30 independent-approval/execution contract and BP11 emergency override integration. | PARTIAL | Map all restricted workflows and prove independent execution/review where required. |
| BP42-AT-07 Temporary/delegated authority | In-memory and durable issuer-bound, scoped, time-bounded delegation and revocation tests. | PARTIAL | Complete policy governance, subdelegation rules and all-consumer expiry/revocation checks. |
| BP42-AT-08 NPC/player separation | Canonical player/NPC Director actors; trusted host adapter rejects forged identities and credentials; BP36 NPC knowledge projection rechecks each information reference, source event, source reference and source person; BP19 NPC interview responders receive a minimal prompt and every claimed known source must pass an independent injected NPC-source authorizer; missing authorizer fails closed. | PARTIAL | Supply and verify the production NPC-source authorizer against the actual per-person BP03 knowledge projection; cover all generated dialogue paths. |
| BP42-AT-09 Hidden-truth firewall | Central BP42 `reveal_hidden_truth` decision gates both BP09 canonical crime-occurrence and BP14 expanded-context reveal functions; player actor, exact standalone case-sensitive `bingo` trigger and explicit reveal grant are required. Hidden-truth resource prefixes are hard-denied for ordinary read/search actions; BP19 NPC interview source citations also reject BP14 and central hidden-truth namespaces even if the responder lists them as known. | PARTIAL | Adversarial coverage of every search, summary, AI, error, export and indirect inference path. |
| BP42-AT-10 Output enforcement | BP04 player search/inspection entity-scoped grants; BP05 candidate-level reads; BP15 case-scoped and field-level player output; BP16 investigative dialogue now requires explicit source references and per-source BP42 read grants; BP19/BP20 persisted source/field gates; BP09/BP10/BP11/BP12 redaction and handover; BP11 text-record reads/exports recheck source and speaker grants before disclosure; BP36 durable relationship/household/membership readers recheck source, linked-person/premises and restricted-classification grants; BP15/BP17/BP18/BP19/BP20/BP21/BP22/BP23/BP24/BP25/BP26/BP27/BP28/BP29/BP31/BP32/BP33/BP34 guarded outputs; BP41 mailbox/report/notification source rechecks and metadata-only provider delivery; fail-closed legacy search/serverless routes; browser text rendering, no-store, no browser persistence/export surfaces, player error suppression and explicit session logout. | PARTIAL | Complete generated NPC dialogue, remaining media/map derivatives, server logs/telemetry, external provider logs, and cross-domain cache/output proof. |
| BP42-AT-11 Sensitive data handling | Field allowlists and recipient-specific gates now cover BP09/BP10/BP11/BP12/BP15/BP17/BP18/BP19/BP20/BP21/BP22/BP23/BP24/BP25/BP26/BP27/BP28/BP29/BP31/BP32/BP33/BP34/BP41; default-deny sensitive person resources also tested. | PARTIAL | Domain-specific classification and masking matrix for all protected record categories. |
| BP42-AT-12 Audit and review | Durable PostgreSQL audit continuity, append-only update/delete rejection, process-local hash chain, outage-denial audit, separately authorized/audited bounded review and volume-summary monitoring; BP39 physical PostgreSQL restore checks audit-row continuity; indefinite append-only retention is the conservative default. | PARTIAL | Implement scheduled monitoring/alert delivery and an operational review rota; verify the monitor against the authoritative runtime without exposing audit payloads. |
| BP42-AT-13 Integration enforcement | BP04 player lookup; BP05 Chief renewal/succession and candidate reads; BP06/BP07/BP08 database-owned readers/writers; BP09 resource redaction; BP10 movement/observation source revocation; BP11 dispatch-board linked incident/unit/deployment/route reads plus mailbox/notification/report/text-record gates; BP12 handover/location/timeline; BP15 case field gates; BP16 investigative interview dialogue source gates; BP17/BP18/BP19/BP20 output and durable BP38 consumer/source gates; BP21 intelligence; BP22–BP34 player command boundaries; BP36 NPC knowledge and durable social-context checks; BP38 durable canonical-record read/write authorization; BP41 mailbox and notification controls; Simulation Director evidence. | PARTIAL | Finish remaining consumer matrix, generated/NPC/telemetry paths, and prove no local bypass or stale cached grant across all domains. |
| BP42-AT-14 Adversarial evidence | Default deny, explicit deny, provider outage, actor mismatch, source/field denial, export denial, delegation expiry/revocation, BP36 linked-source/classification denial, and BP09/BP14 hidden-truth reveal denial for wrong trigger, missing grant and NPC actor, plus audit tampering tests across the expanded focused suite. | PARTIAL | Full cross-role, cross-case, concurrency, expiry, export and recovery matrix under BP43. |

**No criterion is marked fully verified by this ledger.** The implementation is materially stronger, but the formal completion gate remains unmet. The next implementation priority is a bounded consumer-integration audit for BP42-AT-13 and BP42-AT-10, followed by only the concrete missing gates found there. No production Neon operation was performed.


## 38. BP23 evidence output authorization integration

BP23 now exposes `prepare_exhibit_output` as a BP42-gated disclosure adapter for evidence read/export views. It requires the authoritative game access policy, a canonical exhibit, an explicit action and purpose, a record-level grant, an independent read grant for every linked source, and independent field grants for each requested output field. Export is distinct from ordinary read. The adapter returns only the permitted projection and does not mutate or duplicate the exhibit record.

Focused tests cover successful minimal disclosure, missing export authority, denied source access and omitted fields without field grants. The existing BP23 lifecycle functions remain pure domain transitions; this adapter is the required security boundary for recipient-visible evidence projections. Existing callers must route disclosure through it rather than serializing the raw exhibit.

This closes one concrete BP42 integration gap in BP23, not every evidence mutation, media derivative or other blueprint reader. The new test is included in the focused BP42 workflow, which passed on commit `c2866a1c09e51723d80da5bb5106abbe0cc7a932` in [run 48675237892](https://github.com/Joshuaogri/saltwater/actions/runs/48675237892). BP42 remains PARTIAL pending wider consumer coverage. No production Neon operation was performed.


## 39. BP21 intelligence dissemination authorization integration

BP21 now provides `secure_disseminate` as the guarded dissemination path. It requires three independent BP42 decisions before creating a dissemination record: authority to disseminate the specific intelligence product for the declared purpose, read authority for every referenced intelligence source item, and receive authority for the exact recipient. Missing source or recipient authority denies the operation. The existing pure `disseminate` function remains the domain transition primitive; recipient-facing application code must use the guarded adapter.

Regression tests cover the fully permitted path and independent source/recipient denials. The BP21 suite is included in the focused BP42 workflow, which passed on commit `4c1ad01b207eb77716d948f5894102c35b6ddfe5` in [run 48675434859](https://github.com/Joshuaogri/saltwater/actions/runs/48675434859). This closes the BP21 dissemination boundary only; intelligence item reads, search, summaries, generated dialogue, exports and other domain surfaces still require their own guarded integration. No production Neon operation was performed.


## 40. BP22 crime-scene output authorization integration

BP22 now exposes `prepare_scene_output` for recipient-visible scene projections. It requires a BP42 record-level read or export decision, checks each linked case, incident and recovery reference as a source, and independently filters each requested field. An export requires its own action grant; read permission alone is insufficient. The adapter returns only the allowed projection and leaves the canonical scene unchanged.

Regression coverage proves permitted field projection and denial when export permission is absent. The BP22 suite is included in the focused BP42 workflow. Scene mutation functions remain pure domain transitions and must be invoked through an authorised owning-service route; this adapter covers output disclosure, not every scene operation. No production Neon operation was performed.


## 41. BP15 case output authorization integration

BP15 now exposes `prepare_case_output` for authorised case projections. It requires a BP42 case-level read or export decision, then checks every linked incident, document version, party, related case and classification decision as an individual source. Each requested output field must independently pass `read_field`. The adapter preserves the owning BP15 case record and returns only the authorised projection.

Tests cover the allowed read path, export denial without a distinct export grant, and fail-closed behaviour when one linked source is inaccessible. The BP15 suite is included in focused BP42 verification, which passed on commit `a6c171ab57254a7672f7df2291f5c57edbe8757d` in [run 48675817757](https://github.com/Joshuaogri/saltwater/actions/runs/48675817757). This adapter covers case disclosure; case mutation, search/count aggregation, reports and other output routes still need explicit integration. No production Neon operation was performed.


## 42. BP17 participant information authorization integration

BP17 now provides `authorised_participant_view_bp42`. It requires a canonical BP42 actor and policy, a case/participant-scoped record-read decision, independent read permission for every linked source, and individual field decisions before returning participant information. Sensitive contact references are not returned unless explicitly requested and separately granted; unknown or denied fields are omitted.

Regression tests prove a permitted participant-role projection, omission of an ungranted contact reference and denial when source permission is absent. The BP17 suite is included in focused BP42 verification, which passed on commit `b23021a9afe06477b8cda1a3f84a2a95b8723799` in [run 48676049852](https://github.com/Joshuaogri/saltwater/actions/runs/48676049852). This is a read-projection boundary; participant lifecycle mutations, contact workflows, safeguarding referrals and all recipient-specific outputs still require their own policy checks. No production Neon operation was performed.


## 43. BP18 suspect/offender role-view verification

BP18 already exposes `authorised_role_view_bp42`, which requires a canonical BP42 actor and independent `suspect.read` decisions for every field in the case-scoped role view. The existing BP18 tests exercise denial without grants and permitted field-scoped views. The focused BP42 workflow now runs the full BP18 suspect/offender suite so this integration remains part of the security regression gate. This verifies the role-view boundary only; it does not imply BP18 mutation, search, export or every derivative is universally guarded. No production Neon operation was performed.


## 44. BP16 investigative output and hidden-truth verification

BP16 already exposes a shared output gateway for dialogue, search, counts, caches, media, reports, notifications, exports and visualisations. The gateway requires an investigation-level BP42 decision, individual source-read decisions for source-bearing channels, rejects protected hidden-truth keys recursively and returns a detached JSON-safe payload. Existing tests cover all supported channels, source denial, default deny and nested hidden-truth payload rejection.

The focused BP42 workflow now runs `tests/pkg001/test_bp16_access.py` as a required step. This is the strongest existing cross-channel output contract, but the gateway's presence does not prove every other domain routes through it. No production Neon operation was performed.


## 45. BP34 finance journal disclosure authorization integration

BP34 now provides `prepare_journal_output` for guarded journal views. The adapter requires a BP42 record-level read/export decision, independent permission to read the journal's source reference, a separate permission to read the approving authority reference, and per-field disclosure grants. Export is distinct from ordinary read; missing source or authority access denies the whole request.

Regression tests cover a permitted minimal journal projection, denial of export without an export grant, and denial when the source is inaccessible. The finance suite is included in focused BP42 verification, which passed on commit `75f1ef32a8f1f293d68fd30f6ef22f29b0daf8ce` in [run 48676419620](https://github.com/Joshuaogri/saltwater/actions/runs/48676419620). This covers journal disclosure only; budget, commitment, procurement, payroll and aggregate-report outputs remain to be integrated. No production Neon operation was performed.


## 46. BP33 HR record disclosure authorization integration

BP33 now provides `prepare_hr_output` for leave and attendance record projections. It requires a BP42 record-level read/export decision, independent read access to the linked employment and authority/policy or shift references, and per-field permission for every disclosed field. The adapter returns only the permitted projection.

Regression coverage proves a permitted leave-category view, omission of an ungranted employment reference, and denial of export without a separate export grant. The BP33 suite is included in the focused BP42 workflow, which passed on commit `620d4040a4cd62d92ebec464d3ff7921d7f2cdea` in [run 48676601448](https://github.com/Joshuaogri/saltwater/actions/runs/48676601448). Payroll, broader personnel, recruitment, health, discipline and aggregate HR outputs remain separate integration work. No production Neon operation was performed.


## 47. BP31 professional-standards disclosure authorization integration

BP31 now provides `prepare_standards_output` for protected professional-standards matter views. It requires a BP42 record-level read/export decision, source-read permission for each subject and linked source, and independent field grants. The adapter returns only the permitted projection; a normal read grant does not imply export permission.

Regression tests cover a permitted case-scoped view, omission of fields without field grants and export denial. The BP31 suite is included in the focused BP42 workflow, which passed on commit `da0e39972251d6e369f86e0de02e29b72030d720` in [run 48676763985](https://github.com/Joshuaogri/saltwater/actions/runs/48676763985). This protects the disclosure adapter only; allegations, findings, outcomes, search and other administrative actions still require their own authorised routes. No production Neon operation was performed.


## 48. BP36 durable BP42 authorization adapter regression

The focused BP42 workflow now runs the existing BP36 PostgreSQL authorization adapter contract tests; the expanded suite passed on commit `10e39adc896a879829fbb8886162ad4e5201fc42` in [run 48676898493](https://github.com/Joshuaogri/saltwater/actions/runs/48676898493). These tests verify that player actor references resolve to the matching verified BP42 player principal, NPC Director requests use a distinct trusted service principal, malformed/noncanonical actor references fail closed, missing credentials and BP42 denials remain denials, and credential-resolver errors never become an allow. This adds regression protection for the existing BP36 consumer adapter without changing its persistence or identity model. No production Neon operation was performed.


## 49. BP32 academy learner and assessment disclosure integration

BP32 now provides `prepare_learner_output` for protected learner, attendance, assessment and qualification views. It requires a BP42 record-level read/export decision, independent read access to the canonical person, course, assessment, evidence, assessor and qualification/authority references present on the record, and per-field disclosure grants. A read grant does not imply export authority.

Regression coverage proves a permitted assessment-outcome projection, source-linked access and export denial without a separate export grant. The BP32 training suite is included in focused BP42 verification, which passed on commit `746b65dc4e3552f66e80b9b558af16a726265d06` in [run 48677180916](https://github.com/Joshuaogri/saltwater/actions/runs/48677180916). This covers learner-record disclosure; academy-wide course catalogue, enrolment, instructor, board and aggregate reporting routes remain to be mapped. No production Neon operation was performed.


## 50. BP09/BP10/BP12 consumer regression expansion

The focused BP42 workflow now reruns existing integration suites for BP09 resource field redaction, BP10 field-activity read redaction, and BP12 authorised command handover, location history and operational timeline. These tests exercise real owning-service adapters rather than only the shared authorization primitive. The purpose is to prevent regressions in established cross-blueprint permission boundaries while BP42 coverage expands. They do not prove every BP09/BP10/BP12 mutation or output route is protected. No production Neon operation was performed.


## 51. BP11 operational authorization regression expansion

The focused BP42 workflow now includes existing BP11 dispatch-board authorization, operator-console access, text-record field-redaction and emergency-override permission tests. This adds regression coverage for the operational command/dispatch interface, restricted text and the joint BP30 approval plus BP42 permission gate. These tests supplement the BP41 mailbox/report coverage; the expanded focused suite passed on commit `bed1d95b8c2643f722909654b5be746f9ecdb3f9` in [run 48677534660](https://github.com/Joshuaogri/saltwater/actions/runs/48677534660). They do not imply that every BP11 CAD, contact, radio or dispatch route has completed a full security audit. No production Neon operation was performed.


## 52. BP19 interview record disclosure authorization integration

BP19 now provides `prepare_interview_output` for case-scoped interview projections. It requires a BP42 interview-level read/export decision, independent read permission for each participant and every linked turn source, and field-level permission for each disclosed field. Interview dialogue is therefore not returned merely because a caller knows an interview ID or belongs to the case.

Regression coverage proves a permitted turn projection and export denial without a distinct export grant. The BP19 suite is included in focused BP42 verification, which passed on commit `281f3d344942158bfb878deaf3b184412ca20008` in [run 48677897855](https://github.com/Joshuaogri/saltwater/actions/runs/48677897855). This protects the disclosure adapter; interview creation, turn mutation, corrections, derivative generation, search and all other read routes still require authorised owning-service integration. No production Neon operation was performed.


## 53. BP20 surveillance disclosure authorization integration

BP20 now provides `prepare_surveillance_output` for surveillance-operation projections. It requires a BP42 operation-level read/export decision, source-read permission for the linked case, investigation, authority, each registered surveillance source and each external source reference, plus independent field-level grants. Export remains separate from read.

Regression coverage proves a permitted minimal view and denial without an export grant. The BP20 suite is included in focused BP42 verification, which passed on commit `e089142797f28a270955a197d66a3528102a5346` in [run 48678187177](https://github.com/Joshuaogri/saltwater/actions/runs/48678187177). This protects the disclosure adapter only; observation creation, source management, derivatives, coverage assessments, search and other output routes remain separate integration work. No production Neon operation was performed.


## 54. BP24 forensic examination disclosure authorization integration

BP24 now provides `prepare_forensic_output` for examination projections. It requires a BP42 examination-level read/export decision and independent source-read permission for the linked case, submitted exhibits, requested method, authority, assigned examiner and accepted method where present. Each disclosed field must pass a separate `forensic.read_field` grant. Export is distinct from read.

Regression coverage proves a permitted question-only projection and export denial without separate export authority. The BP24 suite is included in focused BP42 verification, which passed on commit `287b6d73908f20380ebe2392cd09feb39657e02d` in [run 48678539027](https://github.com/Joshuaogri/saltwater/actions/runs/48678539027). This is a disclosure adapter, not a complete guard on forensic examination mutations, report issuance, search or every forensic derivative. No production Neon operation was performed.


## 55. BP25 arrest, warrant and search disclosure authorization integration

BP25 now exposes `prepare_action_output` for arrest, warrant and search records. It derives the protected resource and linked references from the canonical record type, then uses the shared BP42 projection gate for record-level read/export, independent source checks and per-field permissions. The adapter covers the three BP25 record types without duplicating their lifecycle logic.

Regression coverage proves an arrest-record projection and denial of export without a distinct export grant. The BP25 suite is included in focused BP42 verification, which passed on commit `3aab009a1ec5b13bc896d3c23da53429195eb237` in [run 48678744337](https://github.com/Joshuaogri/saltwater/actions/runs/48678744337). Warrant/search mutation, execution, seizure and other derivative outputs remain separate owning-service integration work. No production Neon operation was performed.


## 56. BP26 custody and detention disclosure authorization integration

BP26 now exposes `prepare_custody_output` for custody-record projections. It requires a BP42 custody-level read/export decision, independent read permission for the linked case, arrest, person, facility, cell, receiving custodian and each contact reference, plus per-field grants. This keeps welfare-check and detention details behind the custody record boundary.

Regression coverage proves a permitted status-only projection and denial of export without separate export authority. The BP26 suite is included in focused BP42 verification, which passed on commit `3590107f8f62ddc6cc1541246d75d27797abdd0e` in [run 48678861742](https://github.com/Joshuaogri/saltwater/actions/runs/48678861742). Custody intake, welfare-check mutation, contact, transfer, release and any external custody interface remain separate authorised-route work. No production Neon operation was performed.


## 57. BP27 legal-process disclosure authorization integration

BP27 now provides `prepare_legal_process_output` for legal-referral and charge-process projections. It requires a BP42 legal-process-level read/export decision and source-read permission for the linked case, person, offence, evidential sources, disclosure references and any decision, charge or court references present. Every requested field is filtered under a separate `legal_process.read_field` grant.

Regression coverage proves a permitted referral-status view and export denial without a distinct export grant. The BP27 suite is included in focused BP42 verification, which passed on commit `f7e2b6e2e9ada6c0465b2cbfbed5ba883df25526` in [run 48679424438](https://github.com/Joshuaogri/saltwater/actions/runs/48679424438). Referral submission, charge decisions, disclosure creation, court filing, search and derivative outputs remain separate authorised-route work. No production Neon operation was performed.


## 58. BP28 court proceeding disclosure authorization integration

BP28 now provides `prepare_court_output` for court-proceeding projections. It requires a BP42 proceeding-level read/export decision and independent read permission for the linked court, BP27 filing, charge, case, person, hearing, material, ruling, sentence and order references present. Each disclosed field is individually filtered.

Regression coverage proves a permitted proceeding-status view and export denial without separate export authority. The BP28 suite is included in focused BP42 verification, which passed on commit `f7e2b6e2e9ada6c0465b2cbfbed5ba883df25526` in [run 48679424438](https://github.com/Joshuaogri/saltwater/actions/runs/48679424438). Filing, hearing, verdict, sentencing, order creation and court search remain separate authorised-route work. No production Neon operation was performed.


## 59. BP29 corrections and sentence-execution disclosure authorization integration

BP29 now provides `prepare_corrections_output` for sentence-execution projections. It requires a BP42 execution-level read/export decision and independent source-read permission for the person, court proceeding, sentence and any institution, admission, supervision or release references present. Each disclosed field requires its own `corrections.read_field` grant.

Regression coverage proves a permitted status-only view and export denial without a separate export grant. The BP29 suite is included in focused BP42 verification, which passed on commit `f7e2b6e2e9ada6c0465b2cbfbed5ba883df25526` in [run 48679424438](https://github.com/Joshuaogri/saltwater/actions/runs/48679424438). Sentence admission, supervision, completion, release and external corrections interfaces remain separate authorised-route work. No production Neon operation was performed.


## 60. BP30 delegated authority and separation-of-duties regression

The focused BP42 workflow now runs BP30 authority-gate and governance acceptance suites; the expanded workflow passed on commit `2611cb6b6384e9bb7c6d0df824eb5198262d2eb6` in [run 48679508216](https://github.com/Joshuaogri/saltwater/actions/runs/48679508216). They cover holder/action/scope/time-bound grants, expiry, revocation, restricted specialist-owner routes and authority provenance. These tests supplement BP42's own player/NPC principal separation, explicit-deny precedence, provider outage and durable delegation checks. BP30 authority does not replace BP42 permission: the emergency-override tests separately prove that a BP30 approval without BP42 permission is denied. No production Neon operation was performed.


## 61. Linked-source completeness hardening

The BP42 disclosure adapters for BP17, BP19, BP22 and BP23 now include their additional ownership references in the source gate: participant case/person/role and safeguarding/referral references; interview case and participant references; scene location and authority references; and exhibit case/scene, custodian, location, package, seal and forensic references. A caller cannot obtain an otherwise-permitted record projection while lacking read permission for these linked records.

The expanded focused BP42 workflow passed on commit `fe70d6f1ab193bd0003f383526d81776e843fbdb` in [run 48680153026](https://github.com/Joshuaogri/saltwater/actions/runs/48680153026). No production Neon operation was performed.


## 62. BP04 officer-authorised property lookup regression

The focused BP42 workflow now runs the existing BP04 police-access adapter suite; it passed on commit `7c3f1b1ed61ea49e9281d98d33ed610b8552ec8f` in [run 48680328731](https://github.com/Joshuaogri/saltwater/actions/runs/48680328731). BP04 lookup searches and inspections require a verified officer principal, entity-specific action/resource grants and a fixed police-workflow purpose; every lookup is audited, and denied or unavailable authorization fails closed. The incident-location resolver separately authorizes incident and address reads before preparing a candidate. This supplements the BP09–BP12 location-history and redaction tests. No production Neon operation was performed.

## 63. BP42-AT-10/13 — direct search-route inventory and fail-closed retirement (2026-12-11)

A source-level review of the current main tree identified two legacy website database-search handlers in addition to the authenticated player API:

- website/api/search.js queried BP02 geography records, including full source-record details and a result count, without a trusted BP42 actor/session or source-level authorization.
- website/api/bp04-search.js could query BP04 property/business archives and return record details and result counts when its legacy environment flag was enabled. It had no trusted BP42 actor/session or source-level authorization. Its process-global index cache was not principal-partitioned.

Neither route is used by the current website/app.js search flow, which submits searches through the authenticated /api/player/command route. Both direct database-search handlers now return a non-disclosing 503 response with no-store headers until a BP42-backed route adapter exists. The BP04 archive decoding/index helpers remain available to their isolated fixture tests; the handler cannot reach the database or populate its cache, even if the old feature flag is set. The current player API host exposes only health, player bootstrap and authenticated player-command routes; it has no report download/export endpoint. The static master-atlas link is a published read-only geometry asset, not a generated protected-record export.

New Node regression tests prove both legacy direct search routes fail closed even when database configuration and the old BP04 feature flag are present. The existing website test workflow is triggered by the new test file.

**Scope limitation:** this closes the two identified unauthenticated direct search/count routes; it does not certify every runtime consumer or every generated dialogue, media, map derivative, error, cache, clipboard, print or export path. The remaining consumer inventory and audit/retention/monitoring work under BP42-AT-12 remain open. No Neon access, migration, upload, database write, credential change or deployment was performed.

## 64. BP42-AT-10/13 — BP41 mailbox directory, send and source controls (2026-12-11)

The BP41 mailbox's player-facing directory and send methods previously bypassed the authorization callback; the player command adapter also failed to pass the trusted player actor to the mailbox methods. The mailbox now requires BP42 permission for directory access, independently checks each returned recipient before disclosure, requires a separate send permission and recipient-read decision before message persistence, and rechecks linked event/source references before notification contents are disclosed. The player command interface supplies its canonical player actor to directory, folder, send, open and archive operations.

Regression tests cover directory-level denial, per-recipient filtering, send denial with no persisted message, wrong-actor rejection and linked-source denial on both list and open. These tests run in the focused BP42 workflow. This closes the identified BP41 mailbox read/write bypasses; it does not certify every BP41 notification delivery/provider route or all other domain consumers. No production Neon operation was performed.

## 65. BP42 focused regression evidence (2026-12-11)

- BP42 focused verification passed on the direct-search and mailbox-security implementation: [GitHub Actions run 48739740046](https://github.com/Joshuaogri/saltwater/actions/runs/48739740046).
- BP41 mailbox and NPC Director integration passed after the trusted actor was added to the integration fixtures: [GitHub Actions run 48739977387](https://github.com/Joshuaogri/saltwater/actions/runs/48739977387).
- Website record-search tests passed after updating two stale UI assertions to reflect the connected authenticated BP41 mailbox: [GitHub Actions run 48739878909](https://github.com/Joshuaogri/saltwater/actions/runs/48739878909).
- The two new direct-search route regression tests passed in that website run.

These focused passes validate the changed routes and mailbox controls, not BP42 closure. BP42-AT-10 still needs the full generated-output, indirect-disclosure, cache and download inventory; BP42-AT-13 still needs complete consumer-to-policy reconciliation; BP42-AT-12 audit review, retention and monitoring remain outstanding.

## 66. Player transport and public-output route inventory — 2026-12-11

A fresh inspection of the current `main` branch records the following transport-level disclosure boundary:

| Surface | Current behaviour | BP42 evidence / limitation |
|---|---|---|
| `POST /api/player/command` | The WSGI adapter accepts command text and an optional request reference only. A trusted server-side resolver supplies the host context; the browser body cannot supply identity. The response sets `Cache-Control: no-store` and `X-Content-Type-Options: nosniff`. | The host adapter resolves an opaque credential, and the PostgreSQL player runtime verifies the session before the command gateway checks the command's catalogue permission. This is command-level authorization, not a substitute for record/source/field checks inside domain output adapters. |
| `GET /api/search` | Retired; returns 503 and no-store headers. | Prevents the legacy unauthenticated geography search disclosure path. |
| `GET /api/bp04-search` | Retired; returns 503 and no-store headers even if the former feature flag is set. | Prevents the legacy unauthenticated property/business archive search path. Pure archive/index helpers are not an HTTP disclosure route. |
| BP41 report export | The service returns an authorization-gated, redacted export snapshot. | No public report download/export HTTP route is currently present in the website API directory; the service does not mint a public URL. |

The current website API directory contains only the two retired search handlers; the player command WSGI route is hosted by the Python runtime. The browser application uses the authenticated player-command route rather than either retired search handler. No report download, generated-file, or export transport route was found in this API inventory.

**Boundary of this evidence:** this closes the current public website-API route inventory only. It does not establish that every direct Python service caller, internal renderer, generated dialogue, map derivative, clipboard/print surface, cache, or NPC knowledge path uses the correct BP42 resource/source/field policy. The command gateway authorizes each command against the player resource. BP04 find/inspect now additionally requires an entity-scoped decision, and BP15 case show/assign now additionally requires a case-scoped decision. Other domain-level record/source/field checks remain independently necessary. These consumers remain in the BP42-AT-10 and BP42-AT-13 inventory until traced and tested. No production Neon access or write was performed.


## 67. BP04 player lookup — entity scope and sensitive output reduction (2026-12-11)

The player command gateway previously checked only the broad `player.command.find` or `player.command.inspect` grant before dispatching BP04 lookup. That did not independently scope the lookup to the requested BP04 entity. The gateway now performs a second BP42 decision before any BP04 search or inspection:

- Search uses `bp04.lookup.search.<entity-type>` against `bp04:<entity-type>:search`.
- Inspection uses `bp04.lookup.inspect.<entity-type>` against `bp04:<entity-type>:<stable-id>`.
- Both use the fixed `player_property_lookup` purpose and require the expected player principal. A denied second decision prevents the lookup command from running.

A separate output review found that ordinary player property/business inspection displayed access-point modes, security-door/lock and access-zone details, utility/facility dependencies, occupancy details and employee names/roles. Those details are no longer included in the ordinary player-facing BP04 summary. The normal view retains the basic property/business identity, address, use/sector/status, establishment names and source/provenance information. Generic entity inspection also omits access-mode, unit-locator and floor-detail fields. The source archive and owning BP04 records are unchanged; this is a reduction of the player-visible projection, not deletion of domain data.

Regression tests cover allowed search and inspection decisions, denial before command dispatch when the entity-scoped grant is missing, and omission of synthetic private employee and physical-security fixtures from player-facing inspection. The BP42 focused workflow now runs these targeted tests. The first expanded workflow exposed two unrelated pre-existing scheduling-fixture errors in the full `test_player_application` module; the BP42 job was narrowed to the four gateway tests relevant to this change, which passed in [run 48741229307](https://github.com/Joshuaogri/saltwater/actions/runs/48741229307). The BP04 player output-redaction tests also passed in [run 48741386768](https://github.com/Joshuaogri/saltwater/actions/runs/48741386768), alongside the entity-scoped gateway tests.

This closes one specific BP04 player disclosure path. It does not complete the full BP04 field-level classification matrix or the BP42-AT-10/13 consumer inventory. No Neon access, migration, upload, database write, credential change or deployment was performed.


## 68. BP15 player case command scope (2026-12-11)

The player-facing `case show` and `case assign` commands call the BP15 case port directly. The case port's `get_case` method is a thin database reader and does not itself invoke BP42. The general `player.command.case` gateway decision therefore did not provide case-level isolation.

The player command gateway now performs a second, case-scoped BP42 decision before dispatch:
- `case show <id>` requires `bp15.case.read` on `case:<id>` for purpose `case_view`.
- `case assign <id> ...` requires `bp15.case.assign` on `case:<id>` for purpose `case_assignment`.

The expected principal must be the authenticated player. A denial prevents the case port from running. Tests cover both allowed action mappings and a denied case read before dispatch. This is a narrow resource-level command boundary; it does not yet replace the BP15 `prepare_case_output` projection for full source/field-level disclosure, nor does it prove every BP15 case lifecycle and history route is guarded.

The two case-gateway tests have been added to the BP42 focused workflow. Verification passed in the BP42 focused workflow [run 48741582312](https://github.com/Joshuaogri/saltwater/actions/runs/48741582312), including both case-gateway tests. No Neon access, migration, upload, database write, credential change or deployment was performed.

## 69. Separately authorized audit review adapter — 2026-12-11

Added `PostgresAuditReader` in `runtime/postgres_security.py` as a narrow audit-review interface. It requires an explicit authorization callback for `audit.read` on `security-audit` with purpose `security_audit_review`; authorization-provider errors and denials fail closed. Queries are newest-first, parameterized, limited to 1–500 rows, and can be bounded by a timezone-aware start time and allow/deny outcome. Returned fields are audit metadata only; the adapter does not expose credentials or protected record payloads. A PostgreSQL integration test covers denied review, authorized filtered review, and the hard result limit.

**Not closed by this implementation:** there is still no approved retention/archival schedule, no scheduled integrity/volume monitoring or alert delivery, and no independently evidenced audit-review workflow/operator assignment. The database remains append-only; no cleanup or retention deletion has been introduced. Production Neon has not been accessed or changed. AT12 remains partial pending those operational controls and verification.

## 70. BP42-AT-12 — independently authorized and audited review access — 2026-12-11

The audit review adapter now requires both a separate authorization decision (`audit.read` / `security-audit` / `security_audit_review`) and a durable review-access recorder. It fails closed if either policy evaluation or the audit-of-audit callback is unavailable; the review event must be recorded before audit rows are queried. The query remains parameterized, newest-first, metadata-only and capped at 500 rows. Tests cover denied review, policy-provider outage, audit-recorder outage, bounded/time/outcome filtering and metadata-only results.

**Verification:** BP42 focused disposable PostgreSQL acceptance run [#48742135624](https://github.com/Joshuaogri/saltwater/actions/runs/48742135624) completed SUCCESS. The workflow applies only BP42 prerequisites to an isolated disposable PostgreSQL service; it does not connect to or modify production Neon.

**Remaining AT12 gap:** BP42 §15 already establishes indefinite append-only retention as the approved default; no automatic deletion or alternative archival lifecycle is enabled. That policy decision is resolved. Scheduled audit-volume/integrity monitoring, operational alert delivery and an independent review rota remain unevidenced. AT12 remains PARTIAL pending those operational controls and verification.

## 71. BP42-AT-12 — authorized audit-volume monitoring summary — 2026-12-11

Extended the PostgreSQL audit-review adapter with a separate `audit.monitor` permission and `security_audit_monitoring` purpose. The read-only aggregate returns event count, denied-event count, first event and latest event since a caller-supplied timezone-aware boundary; it returns no audit payloads. Monitoring access itself must be durably recorded before the aggregate query. Tests cover the separate monitoring grant, denial, aggregate result and review-access record.

**Verification:** BP42 focused disposable PostgreSQL acceptance run [#48742286143](https://github.com/Joshuaogri/saltwater/actions/runs/48742286143) completed SUCCESS with the expanded audit-review test module. No production Neon database was used.

**Remaining operational gap:** this is a callable monitoring primitive, not a scheduled monitor or alerting service. No schedule, alert threshold, notification destination or recovery exercise has been approved and verified. BP42 §15 sets indefinite append-only retention by default; no deletion or alternative archival operation is enabled. AT12 remains PARTIAL.


## 72. BP42-AT-13 — BP06/BP07/BP08 consumer-inventory verification — 2026-12-11

The initial source trace identified these as boundaries requiring explicit verification. A subsequent review of the complete PKG-001 disposable workflow corrected the initial gap assessment:

| Consumer | Authoritative boundary | Verification |
|---|---|---|
| BP06 restricted personnel file | Proposal `0213_bp06_bp42_restricted_personnel_file_reader.sql` supplies the BP42 session/grant-filtered reader. The separate BP06 directory export is purpose-filtered, redacted and audited. `PostgresPersonnelReferenceVerifier` remains an identity/service verifier, not the disclosure gate. | Full disposable acceptance verifies unknown session denial, scoped allow, revoked-session denial, new-session grant inheritance, explicit-deny precedence, purpose-filtered export, redaction and execution ACLs. |
| BP07 promotion panel | The Python record builder's `npc-director:` prefix check is only input validation, not authorization. The actual persistence/read boundaries are database-owned: the promotion-panel reader uses BP42 `read_promotion_panel_record` grants and records allow/deny audit events; the decision writer is also constrained by BP30 authority and the validated board proceeding. | Full disposable acceptance verifies manual promotion decisions, published criteria/tie deferral, confidential review persistence, owner handovers and authority guards. |
| BP08 protected unit roster | Migration 0075 / proposal 0122 applies `read_unit_roster` for `unit/<id>`, deny-overrides-allow, current world tick, active NPC personnel, post ownership and player-bound-person exclusion. | Dedicated SQL acceptance verifies execution ACLs, invalid/null/stale session denial, no-grant denial and explicit-deny precedence. |

**Verification:** full PKG-001 disposable PostgreSQL run [#48742269702](https://github.com/Joshuaogri/saltwater/actions/runs/48742269702) completed SUCCESS for BP06/BP07/BP08 consumer acceptance. A follow-up full run [#48742791435](https://github.com/Joshuaogri/saltwater/actions/runs/48742791435) also passed after switching the BP08 roster-reader check from proposal 0122 to canonical migration 0075. The workflow runs these acceptance scripts against isolated PostgreSQL only. This is disposable evidence only; it does not claim that any proposal was applied to production Neon.

This closes the specific BP06/BP07/BP08 concerns raised in the first-pass inventory. BP42-AT-13 remains PARTIAL until the remaining domain consumers are reconciled end-to-end and all stale-cache, direct-caller and output-path bypasses are excluded. No production Neon access, migration or write was performed.


## 73. BP19/BP20 persisted player output source and field enforcement (2026-12-11)

The production player application connects BP19 interview and BP20 surveillance reads to BP38-backed stores. The player command interface previously read those stores directly and rendered full dialogue, observations, source references and derivatives without invoking the owning blueprints' BP42 projection adapters.

The authenticated command gateway now supplies a trusted, per-dispatch BP42 decision callback to the player interface and clears it immediately after the command. Persisted BP19/BP20 read paths fail closed if that callback is missing:
- Interview list requires a register-level list grant and filters each record through its own read grant.
- Interview show requires the interview read grant, then independent source-read grants for its case, participants and linked turn sources. Metadata, dialogue turns, roles, derivatives and events are returned only when their individual interview.read_field grants are present.
- Surveillance list requires a register-level list grant and filters each operation through its own read grant.
- Surveillance show requires the operation read grant, independent source-read grants for its case, investigation, authority, registered sources and external source references, and field-level surveillance.read_field grants for each returned section.
- Surveillance coverage requires a separate coverage action and the observation-field grant. A record read grant alone does not expose coverage.

The in-memory fallback used by unit tests remains test-only; the production composition injects BP38-backed interview and surveillance stores. Regression tests prove missing authorization denies persisted reads, denied dialogue/observation fields are omitted, coverage is separately gated, and the existing BP38 restoration paths continue to work.

**Verification:** the expanded BP42 focused workflow passed all 55 steps in [run 48746551325](https://github.com/Joshuaogri/saltwater/actions/runs/48746551325), including BP19/BP20 persisted read and mutation checks, BP05 shortlist checks, safe host logging and the owning-service disclosure suites.

**Remaining limitation:** this closes the identified persisted BP19/BP20 player-output bypasses, not every BP19/BP20 mutation, search, derivative, export or notification path. The full AT10/AT13 consumer inventory remains open. No Neon access, migration, upload, database write, credential change or deployment was performed.
## 74. BP42-AT-10/13 — BP15 player case detail field enforcement — 2026-12-11

The `case show` command now performs independent BP42 field decisions for each of its four displayed detail fields (`title`, `case_state`, `owner_ref`, `last_event_tick`) after the existing case-scoped read decision. Fields without an explicit `bp15.case.read_field` grant are omitted. If the per-dispatch BP42 authorizer is absent or unavailable, no case detail fields are returned. Case assignment remains governed by its separate case-scoped action decision.

Tests verify permitted fields, omission of a denied owner field, and fail-closed behaviour without a bound BP42 authorizer. The BP42 workflow now includes this player-command test module.

**Verification:** BP42 focused workflow [#48742960928](https://github.com/Joshuaogri/saltwater/actions/runs/48742960928) completed SUCCESS, including the new BP15 field-level output tests.

**Scope:** this closes the narrow player `case show` field-disclosure path. It does not certify all BP15 reports, history, source-linked documents, exports, notifications or non-player consumers. AT10/AT13 remain open for those surfaces. No production Neon access, migration, upload or write was performed.
## 75. BP42-AT-10 — browser output, persistence and export-surface audit — 2026-12-11

A static audit of the player website found no browser-side `localStorage`/`sessionStorage` persistence, clipboard API, print action, share API, Blob/object-URL download path or download attribute. Browser history records workspace route hashes only. Runtime command responses are paged into `textContent`; BP41 message fields are escaped before HTML insertion. The map link is a static, read-only atlas asset and not a generated protected-record export.

Added `website/tests/bp42-browser-output.test.js` to lock these observed boundaries, alongside the existing direct-search route tests. The retired BP04 search handler no longer imports an unused Neon driver at module load; its legacy HTTP endpoint remains fail-closed and does not query the archive.

**Verification:** BP42 focused workflow [#48746551325](https://github.com/Joshuaogri/saltwater/actions/runs/48746551325) completed SUCCESS, including browser output/storage, direct-search route, BP15 field-level output, BP19/BP20 persisted output and host-log redaction tests.

**Scope:** this is a current website-code inventory, not a browser automation proof against every future extension or external browser/plugin. It does not close generated NPC dialogue, server-side logs/telemetry, map derivative provenance, report/export adapters outside the website, or all non-player consumers. AT10 remains PARTIAL pending the complete cross-domain output matrix. No production Neon access, migration, upload or write was performed.
## 76. BP42-AT-10/13 — notification source revocation on read and interaction — 2026-12-11

Found and closed a BP41 disclosure gap: notification creation checked the source grant, but later notification reads and recipient interactions returned the stored notification without rechecking that source permission. Both `get_notification` and `interact` now re-evaluate the BP42 `read` grant on the original `source:<ref>` before returning notification content. A recipient interaction grant is not treated as a permanent copy of the original source authority.

Added regression tests that create a notification while source access is allowed, revoke that source permission, and verify both read and interaction fail closed. Existing report reads/history/export and mailbox source checks remain in place.

**Verification:** BP42 focused workflow [#48743886522](https://github.com/Joshuaogri/saltwater/actions/runs/48743886522) completed SUCCESS, including the new BP41 notification revocation tests. BP41 focused verification also passed.

**Scope:** this closes the source-revocation bypass for the BP41 notification service. It does not prove every notification producer/consumer, external delivery provider, report output adapter or cache path. AT10/AT13 remain open for the wider output matrix. No production Neon access, migration, upload or write was performed.
## 77. BP42-AT-10/13 — provider delivery result minimisation — 2026-12-11

The BP41 provider delivery mutation previously returned the full notification object to a service actor that only needed to record delivery outcome. It now returns a metadata-only `DeliveryResult` containing notification ID, delivery state, interaction state and receipt reference; notification title, body and source reference are not returned. Idempotent delivery replay returns the same minimal shape.

Regression tests verify the provider result has no body or source fields and that idempotent replay is stable. BP41 notification reads and recipient interactions separately recheck source access after creation.

**Verification:** BP41 focused workflow [#48744099551](https://github.com/Joshuaogri/saltwater/actions/runs/48744099551) completed SUCCESS, including notification/report tests.

**Scope:** this narrows the provider delivery response; external delivery transport, queue persistence, provider logs and every notification consumer still require end-to-end output review. No production Neon access, migration, upload or write was performed.


## 78. BP05 Chief renewal and succession player boundary (2026-12-11)

The player-facing Chief commands previously relied on the generic player.command.chief grant. The gateway now requires separate BP42 actions for reading/responding to the player's renewal offer, opening the succession cycle, recording a candidate assessment and appointing the selected Chief. Candidate assessment also requires a candidate-specific personnel read grant.

Before the shortlist is rendered, the player interface independently requires the succession-read grant and a candidate-read grant for every shortlisted personnel record. If any candidate is not readable, the shortlist is not rendered. The per-command authorization callback is supplied by the authenticated gateway and is now held in a ContextVar with token-based reset, avoiding cross-request credential leakage if the shared player interface is used concurrently.

Regression tests cover the action/resource/purpose mapping, denial before command dispatch, candidate-specific denial and suppression of the entire shortlist when one candidate lacks read permission. The BP42 focused workflow passed all 55 steps in [run 48746551325](https://github.com/Joshuaogri/saltwater/actions/runs/48746551325).

**Scope:** this closes the player command/shortlist disclosure boundary, not every BP05 database writer, board record, personnel file, or NPC Director call path. BP05 consumer reconciliation remains part of AT13. No production Neon access, migration, upload or write was performed.


## 79. BP19/BP20 persisted mutation and request-context enforcement (2026-12-11)

The persisted BP19 interview and BP20 surveillance command paths now require action-specific BP42 grants before reads or writes reach BP38-backed stores. Interview creation, lifecycle changes, turn recording, role assignment, notices, derivatives/translations and disputes are separately scoped. Surveillance creation, authority, lifecycle, source registration/status, observations, source linking and derivatives are separately scoped. Observation and derivative operations also require the relevant source/field permission; list and show retain their register, record, source and field gates.

The authenticated command gateway binds the decision callback using a per-request ContextVar token and restores the prior context in a finally block. This replaces shared mutable callback state and is safe across concurrent request contexts. Tests verify that denied create/turn/observation operations do not mutate the persisted stores, that permitted operations proceed, and that nested request contexts restore the prior authorizer.

**Verification:** the BP42 focused workflow passed all 55 steps in [run 48746551325](https://github.com/Joshuaogri/saltwater/actions/runs/48746551325), including BP19/BP20 persisted read and mutation tests, BP05 shortlist tests, BP30 notification-delivery result tests, BP15 field-level output tests, browser output/storage checks and secret-safe host logging.

**Remaining limitation:** the action names are policy decisions evaluated by the central BP42 authorization service; this work does not create broad default grants. Until a principal has the matching approved grant, the operation remains default-deny. Other BP19/BP20 NPC Director, export, derivative and external-consumer paths still require reconciliation. No production Neon access, migration, upload or write was performed.


## 80. BP42-AT-10 — player host exception-log minimisation and workflow coverage (2026-12-11)

The authenticated player command runtime previously used logger.exception for backend failures. That emitted exception text and a traceback into ordinary host logs; provider/database exception messages can contain protected values or connection details. It now logs only the exception class name and a fixed message, without exception text or traceback, while the player receives the fixed response Command unavailable. A regression test injects a fake connection string/password into an exception and verifies neither appears in captured logs.

The BP42 focused workflow now installs the declared runtime dependencies, compiles the player command runtime, runs its secret-safe logging tests, and watches each source/test path individually. The previous malformed space-separated path entry was split into distinct workflow paths; website/app.js and player_command_runtime.py are explicit triggers. A repository text-source scan now checks common GitHub/AWS/Neon credential and private-key formats without printing matched values. A separate CI guard verifies the BP42/PKG-001 database workflows use disposable PostgreSQL services and that the focused workflow cannot apply migrations or reference production Neon credentials.

**Verification:** BP42 focused workflow [#48746551325](https://github.com/Joshuaogri/saltwater/actions/runs/48746551325) completed SUCCESS with all 55 steps, including the new player runtime log-safety test and API bootstrap tests.

**Remaining limitation:** the regex-based repository scan covers common credential formats, not every possible secret or binary/history artifact. The log fix covers the authenticated player command runtime, not every worker, database driver, third-party provider, web server, telemetry sink or infrastructure log. AT10 remains PARTIAL until those destinations are inventoried and tested. No production Neon access, migration, upload or write was performed.
## 80. BP42-AT-01/02/03/39/43/86 — player authentication hardening and explicit logout — 2026-12-11

The active player API is the Render FastAPI host in `api/server.py`. Bootstrap now requires a configured access key of at least 32 characters, validates the request key with constant-time comparison, and fails closed if the configured secret is missing or weak. The key is supplied through the Render environment (`SALTWATER_PLAYER_ACCESS_KEY`, `sync: false`); it is not committed to the repository. The browser requires a 32-character minimum and keeps the returned bearer session in memory only.

Added `POST /api/player/logout`: it verifies the bearer session, restricts revocation to the configured single-player principal, revokes that session and appends a `session.logout` audit event. The console now exposes a Sign out control that calls this route and clears the in-memory credential after confirmed revocation. Session responses remain `no-store` through the API middleware.

Two stale serverless adapters under `api/player/` previously had a different cookie/SSO trust model and could mint or consume sessions independently of the active Render API. Both legacy routes now return 410 Gone with no database access. This prevents accidental deployment of a second, weaker authentication boundary; the Render API remains the sole player host.

**Verification:** BP42 focused workflow [#48745790125](https://github.com/Joshuaogri/saltwater/actions/runs/48745790125) completed SUCCESS, including high-entropy bootstrap, missing/weak-key denial, wrong-key denial, authenticated logout, wrong-principal denial and retired-route tests. Website regression [#48745790256](https://github.com/Joshuaogri/saltwater/actions/runs/48745790256) also completed SUCCESS.

**Remaining authentication operations:** no access-key rotation/recovery workflow, distributed login rate limiter, external identity provider or independently verified production secret rotation is claimed. The configured long random access key is the current abuse-resistance control. No Render secret was read or changed, and no production Neon access or write was performed.
## 81. BP42-AT-12/86 — atomic logout audit and physical-restore continuity — 2026-12-11

Player logout now revokes the verified session and appends its `session.logout` audit event inside the same PostgreSQL transaction. The new transaction-scoped helpers (`PostgresSessionLifecycle.revoke_in_transaction` and `PostgresAuditSink.append_in_transaction`) ensure an audit insert failure rolls back the revocation rather than leaving an unaudited logout. Tests verify session/principal scoping, inactive-session behaviour, timezone-aware timestamps and the API route's audit event.

The BP39 physical PostgreSQL backup/restore integration test now inserts a uniquely identified BP42 audit event before backup and confirms it survives restore in `sw_auth.audit`. This complements the existing durable-audit/new-connection and append-only update/delete rejection tests.

**Verification:** BP42 focused workflow [#48746558264](https://github.com/Joshuaogri/saltwater/actions/runs/48746558264) completed SUCCESS, including bootstrap, logout, session lifecycle and workflow-safety tests. Full PKG-001 disposable PostgreSQL validation [#48746077659](https://github.com/Joshuaogri/saltwater/actions/runs/48746077659) completed SUCCESS, including the BP39 physical restore integration.

**Remaining AT12 gap:** the retention policy is already explicit in BP42 §15: indefinite append-only by default, with any alternative requiring BP-44 approval and integrity-preserving review continuity. Scheduled monitoring/alert delivery and an operational review rota still need to be exercised. No production Neon access, migration, upload, write or secret change was performed.
## 82. BP42-AT-08/09/13 — hard hidden-truth resource deny and NPC knowledge source gates — 2026-12-11

The durable `AuthorizationService` and in-memory `GameAccessPolicy` now hard-deny ordinary actions against `hidden_truth` and `hidden-truth` resource namespaces. A broad `read`, `read_hidden_truth` or `search` grant cannot override this deny. The only permitted hidden-truth pathway remains the exact, standalone, case-sensitive `bingo` trigger by the player, plus its explicit reveal grant.

Found and closed a BP36 NPC-knowledge projection gap: a person-level grant alone previously allowed all stored knowledge metadata to be returned. `PostgresBP03PersonKnowledgeReader` now checks each knowledge item's information reference, source reference, source event and source person through BP42 before returning it. Items with inaccessible sources are silently omitted; policy-provider errors fail closed with a generic error. No knowledge content is copied or exposed by this projection.

Regression tests include broad-grant hidden-truth bypass attempts in both authorization engines and BP36 knowledge rows with hidden-truth, denied-source, allowed-source and missing-source-person cases.

**Verification:** BP42 focused workflow [#48747547469](https://github.com/Joshuaogri/saltwater/actions/runs/48747547469) completed SUCCESS, including BP36 NPC knowledge, BP42 hidden-truth and BP16 investigative output tests.

**Scope:** this closes the tested BP36 knowledge projection and central hidden-truth resource-prefix bypass. Other NPC dialogue, summaries, inferred knowledge, map/report derivatives and all remaining hidden-truth indirect paths still require the full adversarial matrix. No production Neon access, migration, upload or write was performed.
## 83. BP42-AT-10/13 — BP36 social-context source, linked-identity and classification enforcement — 2026-12-11

The BP36 relationship, household and membership read adapters previously checked only the aggregate record grant before returning nested source references, linked person/premises references, event history and the relationship visibility classification. They now require independent BP42 `read` decisions for the source and linked references before returning the projection. Non-public relationships additionally require the separate `social_context.relationship.read_classified` decision scoped to the record and its classification. Each historical event source is rechecked as well. Any denial or policy-provider failure fails closed.

The BP42 workflow now includes the full BP36 social-context acceptance module. Tests cover denied relationship source/person links, denied restricted classification, public relationship handling, household premises/source checks, membership person/source checks and the complete decision audit trail. The existing BP03 NPC-knowledge projection fixture now explicitly grants each information, source, event and source-person reference it expects to receive.

**Verification:** BP42 focused workflow [#48750915542](https://github.com/Joshuaogri/saltwater/actions/runs/48750915542) completed SUCCESS. The new BP36 relationship/household/knowledge suite passed, along with the existing durable authorization adapter, NPC knowledge/hidden-truth and browser output tests.

**Scope:** this closes the inspected BP36 social-context read adapters and adds their tests to BP42's focused gate. It does not certify every BP36 write path, every social-context consumer outside these adapters, or all other domain disclosure routes. AT10/AT13 remain open. No production Neon access, migration, upload, database write or credential change was performed.
## 84. BP42-AT-10/13 — BP11 text-record source revocation before read and export — 2026-12-11

BP11 text-record reads previously relied on the text-record permission and field redaction without rechecking the original source permission. Exports likewise could invoke the exporter before confirming the current source grant. The service now resolves the canonical record before export, requires the separate record-read grant and rechecks the source grant before invoking the export port. Normal reads recheck source permission before returning any record projection. A linked speaker reference, when present, also requires its own read grant. Source references are normalized without double-prefixing an existing `source:` namespace.

Regression tests verify a source denial prevents text-record read disclosure and prevents the export port from being invoked. The BP42 focused workflow already includes the BP11 text-record test module.

**Verification:** BP42 focused workflow [#48751398395](https://github.com/Joshuaogri/saltwater/actions/runs/48751398395) completed SUCCESS, including BP11 text-record redaction/source tests and the BP36 source/classification tests.

**Scope:** this closes the inspected BP11 text-record read/export source-revocation path. The underlying export provider's external transport, retention handling and every other BP11 output/consumer remain subject to the wider AT10/AT13 inventory. No production Neon access, migration, upload, database write or credential change was performed.
## 85. BP42-AT-10/13 — durable BP36 social-context reader and writer gates — 2026-12-11

A second pass against the actual `BP36PostgresWriter` found that the durable PostgreSQL paths did not inherit the checks added to the pure projection helpers. The durable relationship, household and membership readers now recheck source access and linked person/premises access before returning data. Restricted/confidential relationships require a separate classification grant. Household reads authorize each current membership, its source and linked person before fetching membership details; membership reads also check the linked household and predecessor membership reference.

Durable BP36 writes now require the relevant source and linked-person reads in addition to their action-scoped create/transition/end permission. Relationship creation checks each participant; household membership creation checks the person and source; household creation checks its source and premises. These decisions use the existing BP42 callback and are not a second policy engine.

Added the durable BP36 PostgreSQL test module to the BP42 focused workflow and expanded tests for read decision ordering, per-membership source/person checks, classified relationship denial, and source/person write grants.

**Verification:** BP42 focused workflow [#48751938212](https://github.com/Joshuaogri/saltwater/actions/runs/48751938212) completed SUCCESS, including the durable BP36 PostgreSQL reader/writer suite, BP36 social-context projection suite, NPC knowledge/hidden-truth tests and BP11 text-record source tests.

**Scope:** this closes the inspected BP36 durable relationship/household/membership access boundary. It does not certify all future BP36 query shapes, every domain consumer, or the complete output/hidden-truth matrix. AT10/AT13 remain open. No production Neon access, migration, upload, database write or credential change was performed.
## 86. BP42-AT-08/09/13/14 — BP09/BP14 hidden-truth reveal requires central BP42 decision — 2026-12-11

Found two reveal helpers that enforced only the literal `bingo` string and did not require a player actor or an explicit BP42 grant: the canonical BP09 `crime_occurrence.reveal_hidden_truth` helper and the BP14 expanded hidden-context helper. Both now require a typed `GameActor`, the central `GameAccessPolicy`, and a successful `reveal_hidden_truth` decision on `hidden_truth` for purpose `exact_bingo_reveal`. The central policy enforces the player-only actor and exact standalone case-sensitive trigger; an explicit reveal grant is still required. The BP14 wrapper now passes the actor and policy through rather than creating a second reveal route.

Regression tests cover wrong trigger/case, missing reveal grant and NPC Director attempts in both canonical and expanded occurrence paths. The BP42 focused workflow now watches and executes both owning-domain test modules.

**Verification:** BP42 focused workflow [#48752858342](https://github.com/Joshuaogri/saltwater/actions/runs/48752858342) completed SUCCESS, including the new BP09 and BP14 reveal tests, BP36 durable source/classification tests and BP11 text-record source tests.

**Scope:** this closes the two inspected direct reveal helpers. It does not prove every NPC dialogue, AI summary, map/report derivative or indirect hidden-truth inference path; AT08/09/10/13/14 remain PARTIAL. No production Neon access, migration, upload, database write or credential change was performed.
## 87. BP42-AT-08/09/10/13/14 — NPC interview input minimisation and hidden-source rejection — 2026-12-11

The BP19 `npc-turn` path previously passed the entire interview record to the NPC responder. That record could contain player-held dialogue, participant lists, case references, derivatives and prior events that the interviewed NPC was not entitled to know. The responder now receives a frozen `NPCInterviewPrompt` containing only the interview ID, current state and tick; it no longer receives the player's full record. The response still has to cite a source in its declared known-source set, and BP19 now uses BP42's central hidden-truth namespace predicate to reject `hidden_truth`, `hidden-truth` and BP14 hidden-truth source references even if the responder lists them as known.

Regression tests prove the prompt excludes turns, case ID, participants and derivatives, and that hidden-truth source namespaces are rejected. The BP42 focused workflow now runs these NPC interview knowledge/input-minimisation tests.

**Verification:** BP42 focused workflow [#48753860034](https://github.com/Joshuaogri/saltwater/actions/runs/48753860034) completed SUCCESS, including the NPC interview, BP36 durable social-context and BP09/BP14 reveal tests.

**Remaining limitation:** `npc_interview_responder` remains a trusted injected provider; the caller does not yet independently reconcile every returned `known_source_refs` item against that NPC's authoritative BP03 knowledge projection. The hidden-truth namespace hard deny is not a substitute for that per-NPC source check. AT08/09/10/13/14 remain PARTIAL. No production Neon access, migration, upload, database write or credential change was performed.
## 88. BP42-AT-08/10/13/14 — independent per-NPC source authorization for interview turns — 2026-12-11

The BP19 NPC interview path now requires a separate `npc_source_authorizer(npc_ref, source_ref, tick)` callback in addition to the trusted response generator. Every source in the response's `known_source_refs` collection is independently checked for that exact NPC before the answer is accepted. A missing authorizer, malformed source list, denial or provider exception fails closed and the turn is not persisted. The callback is threaded through `PlayerCommandInterface`, `create_postgres_player_application` and `PostgresPlayerCommandRuntime` as an explicit trusted integration seam.

Tests verify that an NPC answer is accepted only when the independent source authorizer approves its sources, that the responder is not called when the authorizer is missing, that the prompt does not contain player-held interview content, and that hidden-truth source namespaces remain denied.

**Verification:** BP42 focused workflow [#48754692872](https://github.com/Joshuaogri/saltwater/actions/runs/48754692872) completed SUCCESS, including the NPC interview knowledge/input-minimisation tests, BP36 durable social-context tests and BP09/BP14 hidden-truth tests.

**Remaining limitation:** the callback is now mandatory for disclosure but still must be connected to the authoritative BP03 per-person knowledge projection in the production NPC Director composition. The code does not invent that credential/provider or accept the response generator's self-declared source list as proof. AT08/10/13/14 remain PARTIAL. No production Neon access, migration, upload, database write or credential change was performed.
## 89. BP42-AT-08/13/14 — mandatory NPC source-authorizer integration seam — 2026-12-11

Completed the BP19 integration contract identified in section 88: `npc_source_authorizer` is now a first-class optional dependency on the player interface, application factory and authenticated player runtime. Although optional at composition time, it is mandatory at the `npc-turn` disclosure boundary. If it is absent, the responder is not invoked. If present, every claimed known source is checked for the exact NPC and current simulation tick; any non-true result or exception prevents the answer from being recorded. This avoids treating a response generator's self-declared source list as authorization.

The BP42 workflow includes tests for application forwarding, the no-authorizer fail-closed path, per-source approval, prompt minimisation and hidden-truth namespace denial.

**Verification:** BP42 focused workflow [#48754692872](https://github.com/Joshuaogri/saltwater/actions/runs/48754692872) completed SUCCESS.

**Remaining limitation:** a reusable `create_bp03_npc_source_authorizer` now performs the BP03 per-person knowledge projection and exact source match under a canonical BP42 NPC Director service principal. The production composition still needs to inject the trusted NPC-reference-to-BP03-person resolver and the actual Director service credential; the interface deliberately fails closed until both are connected. No production Neon access, migration, upload, database write or credential change was performed.
## 90. BP42-AT-10/13/14 — BP16 investigative interview dialogue source gate — 2026-12-11

Found that `PostgresBP16PlayerService.show_interview` returned BP19-owned interview turns through the shared BP42 output gateway but did not pass their source references into that gateway. An investigation-read grant could therefore expose a turn whose underlying source was not readable. The service now supplies the interview record reference and every cited turn source to `prepare_investigation_output`; each is checked independently before dialogue is rendered. The shared gateway now requires explicit source references for the dialogue channel, not only search/count/cache/export channels. The central source gate also avoids double-prefixing already namespaced `source:` references and continues to hard-deny hidden-truth source namespaces even when a broad source grant exists.

Tests cover an allowed source-backed interview, a denied turn source, dialogue output without any source list, and already-namespaced/hidden-truth source references. The BP42 workflow now executes the BP16 interview dialogue source-authorization tests and the full BP42 game-access suite.

**Verification:** BP42 focused workflow [#48755742616](https://github.com/Joshuaogri/saltwater/actions/runs/48755742616) completed SUCCESS, including BP42 source-gate normalization, BP16 investigative output/hidden-truth tests and BP16 interview dialogue source authorization tests.

**Scope:** this closes the inspected BP16 player interview-dialogue output path. It does not certify every other generated dialogue or external NPC/AI response. AT10/13/14 remain PARTIAL. No production Neon access, migration, upload, database write or credential change was performed.
## 91. BP42-AT-10/13/14 — BP19 interview list and creation linked-record authorization — 2026-12-11

A BP19 consumer review found that the persisted interview list displayed each interview's linked case ID after checking only the interview record, and interview creation checked only the interview-register create action. The list now requires a separate BP42 read decision for the linked case before the interview appears; inaccessible entries are filtered into the existing non-disclosing empty state. Interview creation now requires read permission for both the linked case and participant before any interview record is written. Existing interview show already rechecks case, participant and turn-source references before rendering.

Added regressions for case-denied list filtering and create denial with no persisted interview. The focused BP42 workflow runs these alongside BP19 persisted output, mutation, NPC knowledge and BP16 dialogue source tests.

**Verification:** BP42 focused workflow [#48756509970](https://github.com/Joshuaogri/saltwater/actions/runs/48756509970) completed SUCCESS, including BP19 interview list/create linked-source tests, BP19 NPC interview source authorization and BP16 interview dialogue source tests.

**Scope:** this closes the inspected BP19 list/create linked-record paths; derivative, notice, role, dispute and every external interview export/provider path remain in the broader AT10/13 consumer inventory. No production Neon access, migration, upload, database write or credential change was performed.
## 91. BP42-AT-10/13 — BP32 Academy learner action and person-scope gates — 2026-12-11

The player-facing BP32 Academy command path previously allowed learner-sensitive actions to proceed under only the broad player command grant. The Academy command handler now requires a distinct BP42 action/resource/purpose decision for each protected action, including instructor conversations, fitness records, enrolment, eligibility, learner obligations, transcripts, notifications, honours and recruit progression. Actions that identify a learner also require a separate `read` grant for that canonical person resource before the learner record is accessed or changed. Public course/school catalogue browsing remains available as reference material.

Regression tests verify that a fitness write is denied when the action grant exists but the target-person read grant is missing, that denial occurs before any fitness state is mutated, that sensitive instructor interaction fails closed without a BP42 authorizer, and that the existing recruit progress flow works when the required decisions are allowed. The new tests are included in the BP42 focused workflow.

**Verification:** BP42 focused workflow [#48757152847](https://github.com/Joshuaogri/saltwater/actions/runs/48757152847) completed SUCCESS (66/66 steps), including the new BP32 Academy player authorization tests and the existing BP32 learner disclosure suite.

**Scope:** this closes the player-facing Academy command action and the explicitly mapped person-reference gates. Record-ID-based operations still require a complete record-to-person reconciliation and independent field-level review; NPC Director academy-cycle operations and any external Academy consumers remain in the wider AT10/AT13 inventory. No production Neon access, migration, upload, database write, credential change or deployment was performed.
## 92. BP42-AT-10/13 — BP32 record-ID and cohort learner resolution — 2026-12-11

Extended the Academy person-scope gate beyond commands that carry a person reference directly. Learner-record operations now resolve the associated learner before disclosure or mutation for qualification actions, BP06/BP08 handoff inspection, remedial enrolment, appeals and credit awards. Appeal decisions resolve their linked learner record; honours actions resolve the referred person; recruit cohort and graduation views resolve the cohort's learner; and obligation detail reads require the named person's read grant. Unknown record references do not produce learner details, and the action-specific permission remains required.

Updated the BP32 test fixtures to supply explicit test-only BP42 grants rather than silently bypassing the new production boundary. Added a regression proving that a handoff lookup is denied when its action grant is present but the linked learner's person-read grant is absent.

**Verification:** BP42 focused workflow [#48757708620](https://github.com/Joshuaogri/saltwater/actions/runs/48757708620) completed SUCCESS (65/65 steps). BP32 full focused workflow [#48757675515](https://github.com/Joshuaogri/saltwater/actions/runs/48757675515) completed SUCCESS.

**Remaining BP32 review:** the separate `training` command family and any NPC Director or non-player Academy consumers still require their own end-to-end action, record, source and field inventory. This section does not mark all BP32 Academy/training surfaces complete. No production Neon access, migration, upload, database write, credential change or deployment was performed.
## 93. BP42-AT-10/13 — BP32 training register, learner reads and mutations — 2026-12-11

The separate BP32 `training` command family had a second disclosure/mutation path outside the Academy handler. It now requires: a register-level `list` grant before listing; independent record-read and person-read grants for each learner included in a list; a record-read plus person-read grant before `training show`; an action-specific `bp32.training.*` grant for course registration, enrolment, attendance, completion, assessment, qualification award and withdrawal; and a separate person-read grant before learner enrolment or any record action. Unauthorized learner rows are omitted from list results rather than exposing their existence or counts.

Added regression coverage for filtered learner lists, record/person read composition, action denial before mutation, course-registration denial and enrolment denial when the action grant exists but the target-person read grant does not. Existing BP32 player tests now inject explicit test-only allow policies, so they exercise the real guarded interface rather than relying on a missing authorizer.

**Verification:** BP42 focused workflow [#48758413247](https://github.com/Joshuaogri/saltwater/actions/runs/48758413247) completed SUCCESS (65/65 steps), including the full `tests.pkg001.test_bp32_player_interface` module and the BP32 learner disclosure suite. BP32 focused workflow [#48757675515](https://github.com/Joshuaogri/saltwater/actions/runs/48757675515) also completed SUCCESS for the wider Academy/recruit suite.

**Scope:** this closes the inspected player-facing BP32 Academy and training command boundaries. It does not certify every NPC Director academy-cycle, instructor, assessor or registrar service path, or all source/field classifications for BP32 records. Those remain in the AT10/AT13 consumer inventory. No production Neon access, migration, upload, database write, credential change or deployment was performed.
## 94. BP42-AT-12 — retention-policy reconciliation — 2026-12-11

Reconciled the audit-retention evidence against the governing BP42 §15 policy. The approved default is indefinite append-only retention: no automatic expiry or deletion is permitted. Archival, compression, partition retirement or any shorter retention period requires a BP-44-approved change, preserves audit integrity and continuity, and keeps separately authorized review available. The existing PostgreSQL append-only guard and restore-continuity tests support this default; no retention cleanup or archival mechanism is enabled.

This resolves the retention-policy definition gap without inventing an arbitrary number of days or introducing a destructive job. BP42-AT-12 remains PARTIAL because scheduled audit-volume/integrity monitoring, alert delivery, recovery exercise and an independent review rota are not yet operationally verified. No production Neon access, migration, upload, database write or secret change was performed.
## 95. BP42-AT-08/10/13/14 — BP19 NPC source authorization adapter from BP03 knowledge — 2026-12-11

Added `create_bp03_npc_source_authorizer` alongside the existing `PostgresBP03PersonKnowledgeReader`. It accepts a trusted resolver from the NPC's canonical `npc:` reference to a BP03 person ID and a BP42 authorization callback bound to a canonical NPC Director service principal UUID. For each cited source, it loads that person's knowledge projection at the current simulation tick and accepts the citation only when the exact information or provenance reference is present in the visible projection. Source prefixes are normalized; hidden-truth namespaces and knowledge rows linked to hidden-truth information are rejected even if a test or misconfigured policy callback returns broad allows. Invalid mappings, provider failures, missing knowledge and malformed identities fail closed.

Regression tests cover exact per-person knowledge matches, source-prefix normalization, unknown NPC mapping, policy outage, malformed Director identity and hidden-truth rows. No new knowledge store or database schema was introduced.

**Verification:** BP42 focused workflow [#48759335021](https://github.com/Joshuaogri/saltwater/actions/runs/48759335021) completed SUCCESS (65/65 steps), including the expanded BP36 NPC knowledge and hidden-truth suite.

**Remaining production integration:** the active player API does not currently provide the trusted NPC-to-BP03 person resolver or the NPC Director service credential to this adapter. Therefore the existing BP19 command remains fail-closed in that composition; no NPC answer is accepted merely because a responder claims a source. AT08/AT10/AT13/AT14 remain PARTIAL for generated dialogue until those trusted dependencies are supplied and verified. No production Neon access, migration, upload, database write or credential change was performed.
## 96. BP42-AT-10/13/14 — BP27 legal, BP28 court and BP29 corrections command boundaries — 2026-12-11

Found that the player command adapters for legal referrals, court proceedings and correctional sentence execution returned sensitive records and performed state changes without their own BP42 decisions, despite the domain-level disclosure helpers. Added action-specific gates across the three command families.

- **BP27 legal:** register listing is filtered by referral, case, person and source grants; creation requires a distinct create grant plus case/person/source access; show requires referral, case, person and linked-source access; submit, decide, disclose and file require action-specific grants. New disclosure references are checked before linking.
- **BP28 court:** list is filtered by proceeding, case, person and evidence-source grants; receipt requires permission on the court register and read access to the linked legal referral, case, person and sources; show requires proceeding/case/person/material access; hearing, hearing outcome, material admission, verdict and order actions require separate grants. New material sources are checked before admission.
- **BP29 corrections:** list is filtered by execution record, person and court proceeding; sentence receipt requires an action grant plus linked court/person reads; show requires execution/person/court reads; admission, supervision, completion and release require distinct action grants and continued access to the person and court record.

Added player-interface regressions proving that missing case/person/source grants deny legal disclosure, missing case/person/source grants deny court output and evidence admission, and missing court/person/action grants deny corrections operations before state mutation. Existing domain suites continue to run with explicit test-only BP42 grants.

**Verification:** BP42 focused workflow [#48761045818](https://github.com/Joshuaogri/saltwater/actions/runs/48761045818) completed SUCCESS (70/70 steps), including the new BP27, BP28 and BP29 player authorization tests.

**Scope:** this closes the inspected player command paths for BP27–BP29. It does not certify every court, legal or correctional NPC Director service/worker, external export or downstream consumer. AT10/AT13/AT14 remain open for the wider consumer inventory. No production Neon access, migration, upload, database write, credential change or deployment was performed.
## 97. BP42-AT-10/13/14 — BP25 arrest, warrant, search and BP26 custody command boundaries — 2026-12-11

Extended BP42 enforcement into the player command adapters for arrests, warrants, searches and custody. BP25 register listing is now filtered by record, case, person/target, grounds and scope grants. Arrest consideration requires an action grant plus case, person and grounds access; show/decision/execution require record and linked context access. Warrant and search creation require action grants plus case, target and scope access; show/decision/update/state/seizure require separate record/action grants. Seized BP23 exhibits require both exhibit and source reads.

BP26 custody listing is filtered by custody record, case, person and originating arrest. Intake requires an action grant plus linked arrest, case, person, facility and cell reads. Show and custody actions require the custody record, person, case and arrest grants; contact, transfer and accepted transfer resolution also check the linked contact/facility/cell references.

Added player-interface tests for denial before arrest/warrant/search/custody state changes and for independent case/person/ground/target/scope/exhibit/facility/cell decisions. Existing BP25 and BP26 player workflows run with explicit test-only BP42 allow policies.

**Verification:** BP42 focused workflow [#48761723658](https://github.com/Joshuaogri/saltwater/actions/runs/48761723658) completed SUCCESS, including BP25 and BP26 player authorization suites.

**Scope:** this closes the inspected player-facing BP25/BP26 command paths. It does not certify all NPC Director decision services, warrant/custody external interfaces or downstream BP23 exhibit consumers. AT10/AT13/AT14 remain open for the wider inventory. No production Neon access, migration, upload, database write, credential change or deployment was performed.
## 98. BP42-AT-10/13/14 — BP24 forensic examination command boundary — 2026-12-11

Added BP42 controls to the player-facing forensic examination adapter. The register list requires a list grant and filters each examination by record, case and every linked exhibit/source. New examination requests require a distinct request grant plus case and exhibit/source reads. Show requires the examination record, case and exhibit/source grants. Status, finding, report and addendum mutations each require their own action grant and continued case/exhibit/source access.

Added player-command tests for request denial before record creation, case/exhibit denial before output and action denial before status mutation. Exhibit checks require both the BP23 exhibit resource and its source resource, preserving BP23 custody ownership while preventing a forensic record from becoming a disclosure shortcut.

**Verification:** BP42 focused workflow [#48762003753](https://github.com/Joshuaogri/saltwater/actions/runs/48762003753) completed SUCCESS (all focused steps passed), including the new BP24 forensic player authorization suite.

**Scope:** this closes the inspected player-facing BP24 command path; the independent BP24 domain/output adapter and BP23 custody interfaces remain separately governed. AT10/AT13/AT14 remain open for the wider consumer inventory. No production Neon access, migration, upload, database write, credential change or deployment was performed.
## 99. BP42-AT-10/13/14 — BP23 evidence exhibit and custody command boundary — 2026-12-11

Added BP42 decisions to the player-facing BP23 evidence adapter. Register listing now requires a register-list grant and filters exhibits by exhibit, source, scene, case and custodian reads. Registration requires a distinct action grant and source/scene/case reads. Show requires exhibit and linked source, scene, case, forensic, custodian, location, package, seal and assessor permissions. Custody, transfer, acceptance/rejection, condition, packaging, forensic submission/return and quarantine each require their own exhibit-scoped action grant; new custodian, location, assessor and lab references are checked before mutation.

Evidence exhibit checks require both `exhibit:<ref>` and `source:<ref>` access. This preserves BP23 as the owner of the exhibit/custody record while preventing BP22 or BP24 links from becoming an alternate route to the underlying evidence.

**Verification:** BP42 focused workflow [#48762466592](https://github.com/Joshuaogri/saltwater/actions/runs/48762466592) completed SUCCESS, including the BP23 domain disclosure suite and new player evidence authorization tests.

**Scope:** this closes the inspected player-facing BP23 exhibit command path. External evidence export, lab/provider interfaces and other BP23 consumers remain in the wider AT10/AT13 inventory. No production Neon access, migration, upload, database write, credential change or deployment was performed.


## 100. BP42-AT-10/13 — BP38 durable canonical-record read and write authorization — 2026-12-11

A cross-division review found that `PostgresRecordStore` could list, find and return canonical records without a BP42 actor, and its create/correction methods accepted provenance actor metadata without independently checking the current caller's authority. The durable adapter now requires an injected BP42 authorizer and a canonical `authorization_actor_ref` for every create and correction. Writes require the appropriate create/correct action, current source read access and read access to every linked typed reference; corrections additionally recheck access to the existing record, its source and its existing linked references before appending a new version.

Durable reads now require an authenticated BP42 actor and separate record/list/reference decisions. Each returned record rechecks its source permission, projects payload fields independently through `read_field` decisions, and filters linked references whose read permission is absent. Unauthorized records in multi-record lookup/list results are omitted. The BP19 PostgreSQL interview adapter now propagates its actor context through list, lookup, read, create and correction calls. The in-memory BP38 adapter remains a test/preview fixture and accepts the interface arguments without representing production authorization.

Regression tests cover missing-authorizer rejection, denied list/create operations before database access, unreadable linked-reference denial, source revocation, per-field payload filtering and reference filtering. The disposable PostgreSQL integration suite exercises create, correction, idempotency, read/list/reference lookup and BP19 interview persistence with an explicit test-only allow policy.

**Verification:** BP38 focused workflow [#48764858829](https://github.com/Joshuaogri/saltwater/actions/runs/48764858829) completed SUCCESS. Disposable PostgreSQL integration workflow [#48764858865](https://github.com/Joshuaogri/saltwater/actions/runs/48764858865) completed SUCCESS. BP42 focused workflow [#48764858864](https://github.com/Joshuaogri/saltwater/actions/runs/48764858864) completed SUCCESS (79/79 steps), including BP38 durable-record authorization, BP19 consumer tests and the corrected BP22 scene acceptance fixture.

**Scope:** this closes the inspected BP38 PostgreSQL adapter boundary and its BP19 interview consumer. It does not prove that every BP38 caller outside the now-inspected BP19 and BP20 consumers supplies a production actor/provider, nor does it close the remaining cross-division export, notification, report, media, NPC and hidden-truth inventory. AT10/AT13/AT14 remain open. No production Neon access, migration, upload, database write, credential change or deployment was performed.


## 101. BP42-AT-10/13 — BP10 movement and observation source revocation — 2026-12-11

The BP10 movement-history and field-observation readers previously applied record-level and per-field redaction but did not recheck the underlying `source_ref` before returning each derivative. Both readers now independently require current BP42 source-read permission for every movement/observation source. Items whose source permission is denied or unavailable are omitted from the returned history; the source reference itself remains subject to field-level redaction.

Regression tests cover an allowed source, explicit source revocation for movement history and explicit source revocation for observation history. The denial is recorded through the existing authorization audit and does not reveal the protected row through a placeholder or count.

**Verification:** BP42 focused workflow [#48765484550](https://github.com/Joshuaogri/saltwater/actions/runs/48765484550) completed SUCCESS (79/79 steps), including the BP10 movement/observation source-revocation tests.

**Scope:** this closes the inspected BP10 movement and observation derivative source paths. The current field-activity board has no separate source_ref column; its unit, deployment and location context remains subject to its existing record/field authorization. Other patrol, map, report and telemetry derivatives remain in the wider AT10/AT13 inventory. No production Neon access, migration, upload, database write or credential change was performed.

## 102. BP42-AT-10/13 — BP11 dispatch-board linked-record authorization — 2026-12-11

The BP11 dispatch board previously applied board-level and per-field permissions but did not independently check the canonical incident, unit, deployment and route-context records contributing to each row. The incident queue now requires incident-record and linked incident-reference access, plus lead-unit access where present. Unit readiness rows require unit access and independent access to each active deployment reference. Corrected-route queue rows require separate route-assessment, deployment, unit, incident, destination-location and policy reads. Unauthorized rows are omitted before the board snapshot computes its visible counts.

Regression tests prove incident, unit and linked-deployment denials filter the relevant rows, while the existing field-redaction, readiness, deployment-commitment and snapshot tests continue to exercise the board.

**Verification:** BP42 focused workflow [#48765765901](https://github.com/Joshuaogri/saltwater/actions/runs/48765765901) completed SUCCESS (79/79 steps), including the expanded BP11 dispatch-board authorization suite and BP10 source-revocation tests.

**Scope:** this closes the inspected BP11 dispatch-board linked-record paths. It does not certify every CAD worker, BP08 deployment writer, external route provider, dispatch export or downstream report/notification consumer. AT10/AT13 remain open for the wider inventory. No production Neon access, migration, upload, database write, credential change or deployment was performed.


## 103. BP42-AT-10/13 — BP20 durable surveillance store actor propagation — 2026-12-11

The BP20 PostgreSQL surveillance adapter was another direct BP38 consumer. Its list, lookup and persistence calls previously did not pass a canonical BP42 actor into the durable record store. The adapter now requires the actor on list/get/save, propagates it through reference lookup and record reads, and supplies it separately as the authorization actor for BP38 create/correction writes. The active player command composition passes the canonical `player:primary` actor through every BP20 durable list, get and save path. BP20's existing command-level checks still independently govern case, investigation, authority, source and action semantics.

The disposable BP38 database had no registered schema contract for `investigations.surveillance.operation`; added append-only migration `0102_bp38_bp20_surveillance_schema_contract.sql` to register the BP20-owned record shape. The BP38 disposable PostgreSQL workflow applies this migration and now round-trips BP20 operations through the real durable adapter. This is a source-controlled migration only; it has not been applied to production Neon.

Regression coverage includes BP20 player commands, persistence restoration, actor propagation and a disposable PostgreSQL round-trip using an explicit test-only allow policy.

**Verification:** BP38 disposable PostgreSQL workflow [#48767006719](https://github.com/Joshuaogri/saltwater/actions/runs/48767006719) completed SUCCESS, including the new BP20 durable-store integration test. BP42 focused workflow [#48767137508](https://github.com/Joshuaogri/saltwater/actions/runs/48767137508) completed SUCCESS (79/79 steps), including BP20 player command/persistence tests, BP38 durable-record authorization, BP10 source-revocation and BP11 linked-record checks.

**Scope:** this closes the inspected BP20 direct BP38 consumer and registers its durable schema contract. It does not close every BP20 external export/provider or all NPC Director surveillance consumers. AT10/AT13 remain open for the wider inventory. No production Neon access, migration application, upload, database write, credential change or deployment was performed.


## 104. BP42-AT-12 — configurable audit-health threshold evaluation — 2026-12-11

Added a pure evaluate_audit_health policy evaluator for the existing metadata-only PostgresAuditReader.health_summary. It accepts caller-approved maximum silence and denied-event thresholds; it does not embed arbitrary operational thresholds, read audit payloads, or send alerts. It identifies an empty audit stream, a stale stream, a future-dated audit timestamp and a denied-event threshold breach. Invalid timestamps, counts and thresholds fail validation.

Regression tests cover healthy results, stale and elevated-denial results, empty streams, future timestamps and invalid inputs. The disposable BP42 PostgreSQL workflow already includes both the runtime module and this test module, so the new cases are part of its verification gate.

**Scope limitation:** this is the threshold-evaluation component only. A production schedule, approved threshold values, alert destination/delivery and independent review rota remain operational decisions and are not claimed as implemented. No production Neon access, migration, upload or database write was performed. Verification is pending.


## 105. BP42-AT-10/13 — BP19/BP38 application actor composition — 2026-12-11

The active PostgreSQL application factory now constructs the BP19 interview store with the canonical NPC Director service actor reference required by the BP38 durable record adapter. The BP38 store is always constructed with the central BP42 authorization callback. If the trusted BP36 credential resolver is not supplied, the callback returns deny; the actor label by itself is not treated as authentication or permission. When the trusted resolver is supplied, the existing BP36-to-BP42 adapter verifies the opaque credential, expected service principal and service-principal kind before the BP38 record/source/field checks.

A regression test verifies the canonical actor binding and the default-deny behaviour. The BP42 disposable PostgreSQL acceptance workflow **#48772431172** completed SUCCESS, and BP42 focused verification **#48772431412** completed SUCCESS on commit `1f6dc5895dcef8c5a6b2fc10559ccd0fe04a1f36`.

**Scope:** this closes the inspected BP19 application-composition gap and verifies that BP38 does not accept an actor label as authority. It does not supply deployment credentials or claim that the production host has configured the BP03 NPC resolver and BP36 Director credential. Missing credentials remain fail-closed. No production Neon access, migration, upload, database write, credential change or deployment was performed.

## 106. BP42-AT-10/13 — consolidated inspected-consumer inventory — 2026-12-11

This register consolidates the player-facing consumer paths inspected in sections 90–105. “Covered” means the specific path listed has a central BP42 decision and regression evidence; it does not certify the whole division or every consumer of its records.

| Consumer surface | Inspected boundary | Remaining boundary outside this check |
|---|---|---|
| BP16 investigative interview dialogue | Interview record and each turn source are checked before rendering. | Other generated dialogue and external provider/export paths. |
| BP19 interviews | List/create/show linked case, participant and source checks; durable actor propagation. | Derivatives, notices, disputes, role-specific views, exports and production BP03/BP36 NPC credentials. |
| BP32 Academy and training | Player command actions, learner/person resolution, training register and learner mutations. | NPC Director cycles, instructors, assessors, registrars and other external consumers. |
| BP23 evidence | Player exhibit, source, scene, case, custodian and linked-record checks. | External exhibit export, lab/provider interfaces and downstream consumers. |
| BP24 forensic examinations | Player register, request, show and mutation boundaries. | Independent domain/output adapters and external lab/provider paths. |
| BP25 arrests/warrants/searches and BP26 custody | Player list, linked-record reads and action-specific mutation checks. | NPC Director decision services and external warrant/custody interfaces. |
| BP27 legal, BP28 court and BP29 corrections | Player list, linked case/person/material reads and action-specific mutations. | NPC Director workers, external court/legal interfaces and downstream exports. |
| BP10 movement and observations | Current source permission is rechecked before derivative history is returned. | Other patrol, map, report and telemetry derivatives. |
| BP11 dispatch board | Incident, unit, deployment, route and location references checked before visible rows/counts. | CAD workers, dispatch exports and downstream reports/notifications. |
| BP20 surveillance | Durable BP38 list/get/save calls carry the canonical player actor. | Other NPC Director surveillance consumers and external exports/providers. |
| BP38 canonical records | Durable adapter enforces actor, record, source, field and linked-reference decisions; BP19/BP20 consumers inspected. | Any remaining direct BP38 caller not yet inventoried and supplied with a production actor/provider. |

**AT10 cross-cutting open surfaces:** generated reports and files, actual download handlers, browser/object caches, attachment/media delivery, notification previews and indirect disclosures must be checked at their real output routes. Existing browser-output/storage tests do not certify every external or generated-output path.

**AT13 completion rule:** add each newly found consumer to this table with its owner, authorization boundary and test evidence; close only the inspected path. The table is a consolidated first-pass inventory, not a claim that all 44 divisions or all NPC Director and external consumers have been exhausted. AT10/AT13 remain PARTIAL until the remaining output routes and consumer inventory are reconciled.


## 107. BP42-AT-08/14 — BP14 hidden-context test fixture uses central player authorization — 2026-12-11

Updated the BP14 realism regression fixture to call `expanded_hidden_context_for_authorised_reveal` with a typed player actor and an explicit BP42 policy grant for the exact `bingo` reveal. The test no longer calls the protected helper without its required actor/policy context. This is a test-fixture alignment only; no reveal rule was weakened and no hidden truth is returned without the central BP42 decision.

**Verification:** Saltwater fast-feedback workflow **#48772659478** completed SUCCESS, including the focused crime/hidden-truth regression group. BP42 focused and disposable PostgreSQL acceptance also passed on the preceding application-composition commit as recorded in section 105.


## 108. BP42-AT-10/13 — player API output/cache and download-surface inventory — 2026-12-11

A source inventory of the current player-facing HTTP surface found three authenticated player routes: bootstrap, logout and command. The FastAPI response middleware applies `Cache-Control: no-store`, `X-Content-Type-Options: nosniff` and `Referrer-Policy: no-referrer` to responses. The two website search API routes fail closed without their BP42 authorization adapter and return private/no-store cache policy. The legacy serverless bootstrap and command routes remain retired with HTTP 410 and no-store headers. The browser client does not persist command/record payloads or create client-side download, blob, clipboard, print or share surfaces.

Added a regression that exercises the actual player API response middleware and inventories registered API paths, asserting the authenticated bootstrap/logout/command routes exist and no direct download/export/media route is exposed. Existing website tests cover direct-search denial, no-store behaviour, safe text rendering, inbox escaping and absence of browser storage/export primitives.

**Verification:** BP42 focused workflow **#48772957508** completed SUCCESS, including the new player API no-store/download-surface regression and the BP42 browser-output/storage suite.

**Scope:** this inventory covers the routes present in the current repository, not external hosting, proxy/CDN configuration, manually generated files or future routes. No evidence was found of an active direct download/export/media HTTP endpoint in the current player API. AT10/AT13 remain PARTIAL until every report, generated output, external consumer and downstream disclosure route is reconciled. No production Neon access, migration, upload, database write, credential change or deployment was performed.


## 109. BP42-AT-10/13 — BP41 report and notification output boundary — 2026-12-11

Reviewed the existing BP41 output service as a report/notification source rather than adding another export system. Notification reads require notification, recipient and current source permission; delivery metadata is separate from message content. Report generation checks each source before redaction or persistence. Report reads and history recheck each source, and `export_report` requires a distinct `report.export` decision before rechecking the same sources. The export method returns an authorized report snapshot to its trusted caller; it does not create a public download URL.

Existing regressions cover notification source revocation, recipient scoping, report export denial, source denial after export permission, source checks before redaction and report-history source revocation. These are included in the passing BP42 focused verification **#48772957508**.

**Scope:** the BP41 service boundary is covered for these report and notification paths. This does not certify an external file-delivery adapter or future public download route; any such route must independently authorize the report and every source and apply no-store response controls. AT10/AT13 remain PARTIAL for the wider inventory.


## 110. BP42-AT-12 — schedulable audit-health runner and safe alert callback — 2026-12-11

Added `run_audit_health_check` as the small host-schedulable wrapper around the existing authorized `PostgresAuditReader.health_summary` and `evaluate_audit_health`. A trusted host scheduler supplies the cadence, monitor credential, review window, approved silence/denial thresholds and notifier. The runner sends only coded alert names and aggregate counts/timestamps to the notifier; it never sends audit rows, protected payloads or the monitor credential. Healthy results do not generate alerts. Invalid configuration is rejected before the audit query, and alert-delivery failures are surfaced as a bounded error rather than silently reported as success.

Regression tests cover stale/denied alert delivery, healthy no-alert behaviour, safe metadata-only notification, invalid thresholds before database access and notifier failure. BP42 focused workflow **#48773479695** and disposable PostgreSQL acceptance **#48773479722** both completed SUCCESS on commit `143f5996f3bd58bd56481a9629f643592f9ae078`.

**Scope limitation:** the reusable runner and alert contract are implemented and tested, but the authoritative host has not yet supplied its real schedule/cadence, monitor credential, approved threshold values or delivery destination. The independent review rota and operational recovery exercise also remain to be recorded. No production Neon access, migration, upload, database write, credential change or deployment was performed. BP42-AT-12 remains PARTIAL pending those host-operational facts.


## 111. BP42 — legacy SEC-AT-001–142 to formal BP42-AT-01–14 crosswalk — 2026-12-11

The 142 legacy SEC-AT requirements remain traceability material; the 14 BP42-AT criteria in the consolidated catalogue remain the formal sign-off denominator. This first-pass crosswalk maps the legacy requirements to their primary formal owner and records the evidence currently available. A mapped ID is not automatically a passed ID. Each formal criterion remains PARTIAL until its remaining scope and evidence are closed.

| Formal criterion | Legacy SEC-AT coverage | Existing evidence to use | Outstanding reconciliation |
|---|---|---|---|
| BP42-AT-01 Default deny | 003–008, 011–017, 039–042, 115, 117–118, 140–141 | Authorization/session tests; player API and BP42 focused suites. | Exhaust every protected service/API route and prove outage/default-deny behaviour. |
| BP42-AT-02 Actor and role context | 001–002, 009–010, 018, 022, 031, 035–038, 103–105, 127, 133–134 | Player/NPC Director actor separation; service-principal and application-composition tests. | Complete rank, assignment, unit, role, service-owner and environment context mapping. |
| BP42-AT-03 Action-level control | 011–013, 019, 023, 027–029, 032, 087, 111–114 | Action-specific player command and domain-boundary tests; BP30 independent execution. | Remaining approve/delete/admin/bulk operations and all service-side mutations. |
| BP42-AT-04 Record and field scope | 020–022, 049–051, 059–061, 064–065, 071 | Shared redaction tests; BP10, BP11, BP23, BP24, BP32 and BP38 linked-record/field checks. | Full classification inventory and every sensitive record, field, relationship and spatial derivative. |
| BP42-AT-05 Purpose limitation | 018, 022–026, 052–058, 066, 074 | Purpose-bearing grants and source/recipient checks in BP16, BP19, BP23 and BP41. | Full purpose/authority matrix for sensitive domains and service workloads. |
| BP42-AT-06 Separation of duties | 027–030, 098–101, 112–114 | BP30 independent approval/execution contract and acceptance; delegated-authority tests. | Map and verify every restricted workflow requiring independent approval, review or execution. |
| BP42-AT-07 Temporary and delegated authority | 023–026, 031–034, 046, 101, 113, 123 | Delegation lifecycle, expiry, issuer-only revocation, subdelegation and audit acceptance. | Complete transfer/leave/separation recalculation, access reviews and production grant-governance evidence. |
| BP42-AT-08 NPC and player separation | 002, 035–038, 074, 079–080, 127, 138 | Game actor policy; BP19 per-NPC source gate; BP32 and Simulation Director tests. | Supply and verify production NPC-to-BP03 resolver and Director service credential; inventory every NPC worker. |
| BP42-AT-09 Hidden-truth firewall | 075–080, 125, 139 | Exact player-only `bingo` gate; BP09/BP14 reveal tests; hidden-truth namespace hard denies. | Exhaust all report, notification, export, telemetry, operator, NPC and indirect-output paths. |
| BP42-AT-10 Output enforcement | 013, 058–073, 081–087, 111, 121, 124, 130, 141 | BP16/BP19/BP23/BP41 output tests; search-route denial; API no-store and browser-output tests. | Generated files, external downloads, media, OCR/transcripts, CDN/proxy caches and every future output adapter. |
| BP42-AT-11 Sensitive data handling | 049–058, 060–061, 071–073 | Field redaction primitive and integrated personnel, participant, evidence, intelligence, legal and training paths. | Complete classification-to-field matrix and remaining medical, safeguarding, intelligence and financial consumers. |
| BP42-AT-12 Audit and review | 014, 027–028, 033–034, 043–048, 051, 088–096, 098–102, 106–110, 126, 128, 136–137 | Durable append-only audit, authorized metadata reader, retention rule, health evaluator/runner and disposable PostgreSQL tests. | Configure host cadence, monitor credential, approved thresholds, alert destination, independent review rota, incident response and restore exercise. |
| BP42-AT-13 Integration enforcement | 011–013, 031–032, 059–073, 081–087, 097–119, 132, 138, 140, 142 | Consolidated inspected-consumer inventory in section 106 and per-consumer tests in sections 90–110. | Exhaust remaining direct BP38 consumers, all NPC Director workers, downstream integrations and all 44 division boundaries. |
| BP42-AT-14 Adversarial evidence | 120–142 | Focused BP42, disposable PostgreSQL and fast-feedback suites; consumer-specific allow/deny/source-revocation tests. | Produce the complete legacy-ID-to-test-result ledger and finish cross-role, cross-case, concurrency, expiry, recovery and indirect-disclosure scenarios. |

**Reconciliation rule:** the ranges above are the primary traceability map, not a claim that each legacy requirement has already passed. Where one SEC-AT requirement spans multiple formal criteria, it must retain links to each relevant owner. No legacy requirement may be marked VERIFIED solely because a related test or a broader formal criterion passed. The authoritative evidence ledger must identify the exact implementation, test, commit and workflow for each closed requirement.

**Current result:** the 142 legacy IDs are now grouped under the 14 formal owners for focused closure. The matrix is not yet a complete per-ID pass ledger; all 14 formal criteria remain PARTIAL and BP42 is not VERIFIED.


## 112. BP42 — remaining closure gates after simplified integration pass — 2026-12-11

The remaining work is now constrained to these evidence-backed gates; no additional security platform is planned.

1. **AT08 / BP19 NPC knowledge:** connect the existing `create_bp03_npc_source_authorizer` to the trusted NPC Director composition. This requires the authoritative NPC-reference-to-BP03-person resolver and valid BP42 Director service credential. Until supplied, NPC source-backed interview turns remain fail-closed.
2. **AT10 / external output:** the current repository player API has no direct download/export/media endpoint, browser output is no-store/text-only, and BP41 report export is a protected service snapshot rather than a public URL. Any separately hosted file, media, proxy or CDN route must be identified and tested at its actual host boundary.
3. **AT12 / operational audit:** configure the already-tested audit-health runner with the real host cadence, monitor credential, approved thresholds, alert destination and independent review rota; record a restore/recovery exercise. No threshold, credential or destination is invented in source.
4. **AT13 / complete consumers:** finish the 44-division consumer inventory, including NPC Director workers and every remaining direct BP38 caller. Sections 90–110 cover inspected player-facing surfaces only.
5. **AT14 / legacy evidence:** expand the section 111 crosswalk into a per-SEC-AT-001–142 result ledger with exact source, test, commit and workflow evidence; then run the remaining cross-role, cross-case, expiry, concurrency, outage, restore and indirect-disclosure cases.

**Closure standard:** close each gate using the existing BP42 services and the owning blueprint's existing adapters. Add only a small adapter or regression where a real gap exists. Keep the 14 formal BP42 criteria PARTIAL until the linked gates and evidence pass; do not substitute a passing focused workflow for complete 142-ID reconciliation.


## 113. BP42-AT-08/13 — BP19 NPC source gate composed at application boundary — 2026-12-11

The PostgreSQL player-application factory now composes BP19 NPC interview source validation directly from the existing BP03 per-person knowledge reader and BP36/BP42 authorization path. The trusted host supplies two inputs: (1) an authoritative `npc:<ref>` to BP03 `person_id` resolver and (2) the opaque NPC Director service credential resolver. The composition pins the canonical NPC Director service principal and authorizes the BP03 knowledge projection through BP42 before a cited source can be accepted.

If either trusted host input is absent, the application supplies an explicit deny-all NPC source authorizer. It no longer leaves the BP19 source-authorizer slot unset, so the NPC responder's self-declared known-source list cannot substitute for canonical BP03 knowledge. A prebuilt trusted source authorizer remains supported; supplying it together with the BP03 identity resolver is rejected as ambiguous.

**Verification:** application-composition tests cover the BP03/BP36/BP42 wiring, canonical service actor, trusted credential forwarding and default-deny behaviour. Saltwater fast feedback **#48774879049**, BP42 focused verification **#48774879069**, and BP42 disposable PostgreSQL acceptance **#48774879111** all completed SUCCESS on commit `4b87da4600667904a8389192756b5e384d892eb1`.

**Operational boundary:** the code path is now integrated and tested, but the actual host must still provide its authoritative NPC-to-person resolver and Director credential. Until those are configured, NPC interview citations remain denied by design. No NPC identity is guessed, no credential is embedded, and no production Neon access, migration, upload, database write or deployment was performed. This closes the inspected BP19 application-composition gap; it does not close the full NPC Director consumer inventory or BP42-AT-08/13 globally.


## 114. BP42-AT-10/13 — BP41 mailbox BP38 actor propagation — 2026-12-11

A live-interface review found that BP41's in-memory mailbox tests had not enforced the stricter BP38 PostgreSQL method signatures. The mailbox now passes the authenticated canonical player actor to all four record-list calls, and passes `authorization_actor_ref` to every create/correct call. The separate persisted BP38 actor label remains `player` for player-authored records, while the canonical `player:<uuid>` identity is used for BP42 authorization. NPC Director-created messages and notifications pass the Director actor as both the recorded service actor and authorization actor.

Added a strict record-store contract regression that requires the actor keyword on list operations and the authorization actor on all writes. It exercises player send, NPC receipt, Director notification, sent/inbox/notification listing, mark-read and archive. BP41 focused verification **#48775566926** completed SUCCESS on commit `87246c02c88108ab3590f338e34878cfcff4b2f2`.

**Scope:** this closes the inspected BP41-to-BP38 adapter mismatch and verifies the relevant call contract. It does not certify every BP41 notification producer or every BP38 consumer across the 44 divisions. No production Neon access, migration, upload, database write, credential change or deployment was performed.


## 115. BP42-AT-10/13 — BP41 mailbox authorization composition — 2026-12-11

The application factory now reuses the existing BP36-to-BP42 PostgreSQL authorizer for BP41 mailbox actions whenever the trusted player credential resolver is supplied and no narrower mailbox policy is injected. The adapter accepts only the canonical active-player actor and forwards mailbox action, resource and purpose to the central authorization service. A missing player credential resolver leaves mailbox authorization unavailable and fail-closed; an explicitly supplied mailbox callback remains supported.

This removes the need for a second independently implemented mailbox authorization provider while retaining the BP41 message/recipient/source checks and BP38 record-level authorization. Application composition regression **fast-player-interface job 149951073051** passed; BP41 focused verification **#48775752962** and BP42 focused verification **#48775753096** completed SUCCESS on the implementation commit `1a462776704bd611f5da38101531934019731320`.

**Scope:** this closes the default application-composition gap for BP41 mailbox player actions. Host credentials and grants still must be configured by the trusted host. It does not certify every BP41 downstream consumer or external delivery adapter. No production Neon access, migration, upload, database write, credential change or deployment was performed.


## 116. BP42-AT-14 — individual legacy requirement ledger created — 2026-12-11

Created `docs/implementation/test-evidence/BP42-SEC-AT-001-142-LEDGER.csv` with one row for every original `SEC-AT-001` through `SEC-AT-142`. All 142 IDs are present, each has its original requirement text, and each is mapped to one or more of the 14 formal BP42 criteria. No legacy ID is left without an owner mapping. Ninety-six requirements map to multiple formal criteria; those overlaps are retained rather than forcing a misleading one-to-one assignment.

**Evidence status is deliberately `MAPPED_NOT_RECONCILED` for every row.** Implementation references, exact tests, commit SHAs and workflow results are still blank until individually verified. The CSV is therefore a complete per-ID traceability register, not a completed acceptance ledger and not a pass claim. This replaces the earlier coarse range-only crosswalk as the working register for AT14 closure.


## 117. BP42-AT-14 — first individually evidenced legacy rows — 2026-12-11

The per-ID CSV now carries implementation paths, exact test references, commit SHAs, workflow IDs and scope notes for 20 of the 142 legacy requirements. These are marked `PARTIAL_EVIDENCE`, not VERIFIED, because each original requirement is broader than its cited regression or still has untested contexts. The remaining 122 rows remain `MAPPED_NOT_RECONCILED` with no pass inferred.

The first evidenced set covers principal/actor shape, default-deny and explicit-deny, selected authentication failures, BP03 NPC knowledge source gates, exact hidden-truth reveal semantics, audit decision metadata/review, selected fail-closed paths and Simulation Director pause/denial behaviour. The CSV preserves each row's evidence limits and does not convert a passing suite into a blanket criterion pass.


## 118. BP42-AT-14 — session, service identity and field-control evidence mapped — 2026-12-11

Expanded the individual ledger from 20 to 38 `PARTIAL_EVIDENCE` rows. The added rows map focused tests for authentication/authorization separation, expired and revoked sessions, fail-closed verifier/provider outages, principal-kind separation, decision metadata, action-level deny precedence, field-level authorization, BP36 player/Director service identity checks, non-disclosing host errors, sensitive-resource default deny, redaction, bounded metadata-only audit queries and temporary delegation/revocation.

All cited tests are in the passing BP42 focused verification **#48775753096** on commit `1a462776704bd611f5da38101531934019731320`. The evidence remains partial: each row states the test path and implementation file, but the complete domain/operational extent of each legacy requirement is not established by a focused test. The remaining 104 rows remain `MAPPED_NOT_RECONCILED`.


## 119. BP42-AT-14 — output, notification and browser evidence mapped — 2026-12-11

The legacy ledger now contains 51 `PARTIAL_EVIDENCE` rows. This pass added references for BP41 report authorization/redaction/export and notification source revocation; the two retired direct-search endpoints; browser history, logout, text rendering and escaped inbox output; command-host input validation; session logout; backend authorization before command dispatch; and selected public-release and bulk-report controls.

The evidence is deliberately partial. In particular, the absence of a current browser download/share primitive does not prove the absence of every external file/media transport, and BP41's protected report snapshot is not a general bulk-export framework. The remaining 91 legacy rows remain `MAPPED_NOT_RECONCILED`.


## 120. BP42-AT-14 — delegation, lifecycle and audit evidence mapped — 2026-12-11

The legacy register now has 65 `PARTIAL_EVIDENCE` rows and 77 `MAPPED_NOT_RECONCILED` rows. This pass added focused evidence for time-bounded delegation and issuer revocation, session revocation, NPC knowledge limits, BP41 source-by-source report checks, policy-version restrictions, disposable test-database/environment boundaries, default-deny test identities, audit integrity, paused Director security, canonical-clock invariance, downstream authorization outages and attributable audit decisions.

These rows remain partial where the original criterion extends beyond the cited tests—for example personnel lifecycle recalculation, credential rotation, complete policy administration, all downstream outage paths and all operational monitoring. No criterion has been marked VERIFIED solely from this mapping.


## 121. BP42-AT-14 — domain and field authorization evidence mapped — 2026-12-11

The per-ID ledger now contains 76 `PARTIAL_EVIDENCE` rows and 66 `MAPPED_NOT_RECONCILED` rows. This pass adds focused references for authenticated-but-not-authorized command denial, service-boundary rechecks on BP23 evidence and BP24 forensic records, backend enforcement independent of interface visibility, record/source/field/purpose/time scope checks, sensitive health/care default-deny and omission of denied fields.

These references demonstrate selected integrated domain boundaries only. They do not prove the complete 44-division authorization matrix, every role/assignment/location combination, all protected categories or every metadata/side-channel path. The 66 remaining rows have not been individually reconciled.


## 122. BP42-AT-13/14 — shared BP38 consumer composition and live revocation evidence — 2026-12-11

The application-composition regression now asserts that BP19 interviews, BP20 surveillance and BP41 mailbox use the same single BP38 PostgreSQL record-store instance. When the trusted player credential resolver is absent, the shared BP38 authorization callback denies record access. BP41's stricter actor propagation and mailbox authorization composition are separately covered in sections 114–115. The full Saltwater fast-feedback workflow **#48778038723** passed, including the complete player-application composition test module.

The BP42 disposable PostgreSQL suite was expanded to execute live adapter tests for inactive policy restriction, session-without-command-grant denial, immediate permission-grant revocation and role-revocation rechecks. The expanded disposable suite **#48778038742** completed SUCCESS. These results support the 79 `PARTIAL_EVIDENCE` rows now present in the legacy ledger; 63 legacy requirements remain `MAPPED_NOT_RECONCILED`.

**Scope:** the shared-store inventory closes the direct BP38 adapters composed by the current player application (BP19, BP20 and BP41). It does not claim that every one of the 44 divisions or every NPC Director/external consumer has been exhaustively inspected.


## 123. BP42-AT-14 — PostgreSQL session lifecycle and scoped grant evidence — 2026-12-11

The legacy register now has 80 `PARTIAL_EVIDENCE` rows and 62 `MAPPED_NOT_RECONCILED` rows. The expanded disposable PostgreSQL suite **#48778228490** passed additional session lifecycle checks: credential hashing, session issue and verification, revocation, inactive-principal denial, and validation of session lifetime. It also passed PostgreSQL grant filtering by verified principal, action, purpose and resource scope, plus composed command authorization and no-grant denial.

These results support partial evidence for session metadata/lifecycle, action-level authorization, principal-kind and scope separation, and credential revocation. They do not establish the complete officer attribute matrix, credential rotation/recovery, or every domain-specific permission action.


## 124. BP42-AT-14 — intelligence, side-channel and restore evidence mapped — 2026-12-11

The legacy ledger now has 89 `PARTIAL_EVIDENCE` rows and 53 `MAPPED_NOT_RECONCILED` rows. This pass maps BP21 intelligence dissemination source/recipient checks, version-preserving supersession/withdrawal, separate audit-review authority, selected search/browser side-channel controls, BP39 physical backup/restore integration and BP03 canonical-person identity references.

The limitations remain explicit: intelligence source identity handling is not exhaustively covered; search timing, autocomplete, pagination and cache side channels remain open; and restore evidence does not yet prove the complete permissions/provenance/audit continuity matrix. The 53 unmapped rows still need individual reconciliation.


## 125. BP42-AT-14 — security time and policy activation evidence mapped — 2026-12-11

The legacy ledger now has 91 `PARTIAL_EVIDENCE` rows and 51 `MAPPED_NOT_RECONCILED` rows. Additional tests cover expiry/revocation using timezone-aware security timestamps, rejection of naive lifecycle timestamps, and restriction of existing sessions when a policy version becomes inactive.

This is partial evidence only. It does not establish a complete clock model across every subsystem or the full policy authoring, approval, pre-activation test, rollback and review workflow.


## 126. BP42-AT-14 — restore integrity and operator hidden-truth evidence mapped — 2026-12-11

The legacy register now has 93 `PARTIAL_EVIDENCE` rows and 49 `MAPPED_NOT_RECONCILED` rows. Added partial evidence for physical backup/restore validating the hidden-truth permission gate and audit continuity, checkpoint integrity rejecting post-checkpoint changes, version-preserving domain history, and denial of hidden-truth reveal to non-player actors.

This does not establish full backup artifact access protection, secret restoration controls, all domain integrity checks, or a complete operator-dashboard inventory. Those remain explicit open requirements.


## 127. BP42-AT-07/14 — delegation cannot amplify issuer authority — 2026-12-11

Fixed a concrete mismatch in the in-memory BP42 game-access policy. It previously required permission to delegate but did not also require the issuer to hold the requested action/resource/purpose. The policy now checks both permissions before creating a delegation. The PostgreSQL `issue_delegated_authority` function already enforced both checks; the in-memory policy now matches it.

Added regressions proving that an issuer with only `delegate_authority` cannot delegate `case.read`, and that subdelegation is denied unless the delegate separately holds `delegate_authority`. Explicitly authorized subdelegation remains possible. BP42 focused verification **#48779681746** and disposable PostgreSQL acceptance **#48779681513** completed SUCCESS on commit `86d749f7931efb106fdf1c6722a8815df28b7c3f`.

The legacy ledger now has 95 `PARTIAL_EVIDENCE` rows and 47 `MAPPED_NOT_RECONCILED` rows. Delegation is evidenced but remains partial pending the full grant/role/resource/purpose matrix and operational review governance.


## 128. BP42-AT-06/14 — independent execution and conflicted-reviewer evidence mapped — 2026-12-11

The legacy register now has 97 `PARTIAL_EVIDENCE` rows and 45 `MAPPED_NOT_RECONCILED` rows. Added references to BP30's independent-execution identity checks, fail-closed database resolver, conflicted-reviewer rejection, appointed-reviewer requirement and delegated substitution controls. BP42 focused verification **#48779681746** passed the BP30 authority-gate and governance test groups.

This is evidence for selected separation-of-duties and conflict controls, not a claim that every police approval, emergency, procurement or disciplinary workflow has been audited.


## 129. BP42-AT-02/07/14 — scoped authority and governance lifecycle evidence mapped — 2026-12-11

The legacy register now has 99 `PARTIAL_EVIDENCE` rows and 43 `MAPPED_NOT_RECONCILED` rows. Added BP30 authority-gate evidence that grants are restricted to the named holder, action, investigation scope and effective tick, and that revocation takes effect at its recorded tick. Governance tests also cover future decisions remaining inactive, approved decisions becoming active, revocation preventing reactivation and durable authority being queried on each governed action.

This supports partial evidence for acting/specialist authority scope and governance lifecycle. It does not close the full acting-appointment matrix or BP42 policy authorship, review ownership and approval process.

## 130. BP42-AT-10/13/14 — current player-route and browser-output regression recorded — 2026-12-11

The current `main` revision adds a focused route/output regression for the live repository surface. The player API test inventories the registered FastAPI routes, confirms bootstrap/logout/command are present, confirms no direct upload/download/export/media/attachment/thumbnail/OCR/transcript/caption route is registered, and checks no-store and content-sniffing response headers. The website API directory contains only the BP02 and BP04 search handlers; both fail closed without their BP42 authorization adapter and use private/no-store cache controls. Browser-output tests reject browser storage, clipboard, print, blob/object-URL, share and download primitives; command output is rendered as text and inbox fields are escaped.

The per-ID ledger now records partial evidence for SEC-AT-013 against the current route and browser tests. The ledger contains 100 `PARTIAL_EVIDENCE` rows and 42 `MAPPED_NOT_RECONCILED` rows. The latest BP42-focused workflow **#48780397412** and Saltwater fast-feedback workflow **#48780397441** both completed SUCCESS on commit `831982c9985ea278f7cde9191343cb2ce051a231`.

**Limitations:** absence of a route in this repository is not proof that external hosting, proxy/CDN, generated files, future routes or third-party delivery paths are protected. This pass does not implement upload/download/media features, nor does it satisfy their validation/retrieval requirements. Map/deep-link consumers, all remaining BP38/NPC Director consumers, and the 44-division inventory remain open. BP42-AT-10/13 are not closed. The host audit cadence, monitor credential, approved thresholds, alert destination, independent review rota and restore exercise remain unconfigured; BP42-AT-12 is not closed. No production Neon access, migration, upload, database write, credential change or deployment was performed.

## 131. BP42 — complete criterion reconciliation; closure still blocked — 2026-12-11

The original 142-row SEC-AT acceptance ledger has now been reconciled row by row. The 42 previously unmapped rows have been changed to `OPEN_GAP` with an explicit implementation/evidence gap note, inspected source/test locations and the current reconciliation commit. This is a traceability improvement, not a claim that the requirements are implemented. The ledger now distinguishes **100 PARTIAL_EVIDENCE** criteria from **42 OPEN_GAP** criteria; none of the 142 has been promoted to VERIFIED by this reconciliation.

The 42 open gaps include emergency/break-glass access; personnel lifecycle recalculation and grant review; authentication rate limiting, account recovery and step-up; secret provenance and monitoring; information classification and sensitive-domain matrices; relationship/map/cache/media output controls; upload/download validation and retrieval authorization; prompt/untrusted-input boundaries; incident response and policy governance; configuration drift; backup/key controls; bulk grant/revocation atomicity; complete access-path test coverage; population-cap bypass tests; rollback audit preservation; and delivery-channel fixture isolation.

**Closure decision:** BP42 remains **PARTIAL / NOT VERIFIED**. The focused BP42 workflow passing does not satisfy the 42 open gaps or upgrade the 100 partial-evidence criteria. No production Neon database, credentials, host configuration, deployment or external delivery service was changed. The next implementation pass must close the open gaps with actual code and positive/negative/boundary tests, then reconcile every partial-evidence row before any VERIFIED decision.


## 132. BP42-AT-01 — player sign-in attempt throttling implemented and tested — 2026-12-11

The player bootstrap endpoint now applies a bounded failed-attempt window per connecting client address: five failed attempts are permitted in a ten-minute window, subsequent attempts receive HTTP 429 with a Retry-After value, and a successful sign-in clears that client's failure window. The limiter uses a lock for concurrent requests and bounds its in-memory client buckets to 4,096 entries. It does not trust an application-supplied client identifier or store the submitted access key.

Tests cover threshold enforcement, no database access after rejected attempts, successful sign-in reset, window expiry, client isolation, invalid configuration and invalid client keys. BP42 focused verification #48783296925 completed SUCCESS on commit 9a1fd99feb5e5eed451726f536a65c9e4c34f69d.

**Limitations:** the limiter is process-local and is not shared across multiple API workers/instances or an upstream edge. Therefore SEC-AT-039 is recorded as PARTIAL_EVIDENCE, not VERIFIED. Production-wide abuse protection still requires a shared, trusted enforcement point and operational threshold/alert governance. No production Neon or hosting configuration was changed.


## 133. BP42-AT-04 — record-specific permission variation verified — 2026-12-11

SEC-AT-020 is now VERIFIED for the tested PostgreSQL authorization path. The disposable PostgreSQL acceptance test uses the same verified principal, action and purpose against two records of the same type: an explicit record-specific deny blocks case/SEC-42, while a separate explicit record-specific grant permits case/OTHER. This demonstrates that a denial for one case does not become a blanket denial or blanket allow for all cases. BP42 focused disposable PostgreSQL acceptance #48783448171 completed SUCCESS on commit c824c393ea42ea28178f2c806e3cf9e01784a05f.

The verification is limited to the tested record/action/purpose path. It does not establish the full 44-division authorization matrix or all domain-specific record categories.


## 134. BP42-AT-02/14 — account and role creation cannot bypass the population ceiling — 2026-12-11

SEC-AT-133 is now VERIFIED against the disposable BP06 population-cap acceptance. The test fills the canonical population to exactly 10,000, creates an officer principal linked to an already-existing canonical person, assigns that principal a role, and proves both the canonical person count and living population count remain 10,000. It also rejects a principal linked to a nonexistent person and separately confirms a further person/service admission is rejected without changing the headcount. The relevant PKG-001 workflow step 29 in run #48783813640 completed SUCCESS on commit 506365c0df9077ed09677ebb394dcbb6de09569b.

**Workflow qualification:** the overall PKG-001 workflow later failed at a separate BP10 NPC patrol authorization integration test because its BP42 NPC Director authorization was not connected. The population-cap step itself passed; the wider workflow is not claimed as successful.


## 135. BP42-AT-03/06/12 — emergency override expiry and firewall evidence — 2026-12-11

The BP11 emergency override path now requires an attributable reason, exact scope, active BP30 approval with an explicit expiry tick, and a matching BP42 permission. BP30 governance decisions support an optional bounded expiry; the emergency override rejects an unbounded approval and becomes inactive at its expiry tick. The post-event review must be after invocation, have a reason, be performed by a different reviewer, and can be appended only once. BP42 focused verification #48783977147 passed these lifecycle tests.

A further integration regression proves that an emergency override does not disable the hidden-truth firewall: even when the NPC Director has an explicit broad hidden-truth grant, the BP42 central gate denies the read and records the denial while retaining the override's own audit decision. BP42 focused verification #48784187453 completed SUCCESS on commit 147036bdb2097ffdb5b0b5dd9ba966eda33a772e.

**Limitations:** the BP11 override record and post-event review remain in-memory. The downstream domain mutation does not yet revalidate expiry against the authoritative clock at consumption, and the durable PostgreSQL emergency-access/review lifecycle is not implemented. SEC-AT-027 and SEC-AT-028 are therefore PARTIAL_EVIDENCE, not VERIFIED.


## 136. BP42-AT-01 — configured step-up authorization gate implemented and tested — 2026-12-11

The central session authorization service now accepts an explicit set of sensitive action identifiers requiring strong authentication. For a configured action, a valid standard-strength session is denied with an auditable step-up-required reason; a strong session may proceed only if the ordinary action/resource/purpose grant also allows it. Invalid step-up configuration is rejected. PostgreSQL session issuance already supports an authentication-strength field, and the verifier returns the persisted value; the disposable PostgreSQL regression now proves that a strong session is persisted and accepted while a standard session for the same principal is denied.

BP42 focused verification #48784433307 and BP42 focused disposable PostgreSQL acceptance #48784572483 both completed SUCCESS.

**Limitations:** this closes the authorization enforcement half only. A user-facing step-up challenge/verification route, trusted second-factor provider and approved production sensitive-action list are not yet configured. SEC-AT-042 remains PARTIAL_EVIDENCE, not VERIFIED.


## 137. BP42-AT-12/02/13 — environment-secret and disposable-test boundaries strengthened — 2026-12-11

The player API continues to require configured secrets from environment settings and fails closed when the player access key is missing or weak. The workflow-safety regression now also checks that BP42-focused, BP42 disposable PostgreSQL, PKG-001 disposable PostgreSQL and BP11 disposable SQL test workflows use localhost/test-only PostgreSQL credentials and contain no Neon production connection or API-key references. It also retains the committed-secret pattern scan for production source.

In BP42 focused verification #48784771382, the CI database-isolation step (13) and player bootstrap authentication step (17) completed SUCCESS on commit bb81fc8218f404da474ad8c49e1175311a715ae1.

**Limitations:** these controls establish selected repository/CI boundaries only. They do not prove the complete provider secret-store inventory, production secret provenance, access monitoring, rotation, every workflow or developer workstation. SEC-AT-044, SEC-AT-047 and SEC-AT-105 remain PARTIAL_EVIDENCE, not VERIFIED.


## 138. BP42-AT-06/12/13 — attributable governance and emergency-change evidence — 2026-12-11

The existing BP30 governance decision service provides attributable decision events: actor, authority reference, reason, effective tick, unique event identity and monotonic lifecycle history. Tests cover approval activation, suspension/reactivation, revocation without reactivation, and rejection of unknown actors and duplicate events. This is partial evidence for SEC-AT-098; it does not establish distinct policy author/reviewer/approver/deployer separation or a durable policy release/rollback process.

The BP11 emergency override now supplies partial evidence for SEC-AT-101 through its required justification, bounded BP30 approval, expiry check, BP42 permission and independent post-event review. It remains an operational override, not a durable emergency policy-change workflow, and downstream mutation expiry revalidation is still outstanding.

BP42 focused verification #48783977147 and #48784187453 completed SUCCESS for the referenced governance and emergency-override test groups. SEC-AT-098 and SEC-AT-101 remain PARTIAL_EVIDENCE.


## 139. BP42 current closure position — 2026-12-11

The 142-row acceptance ledger currently records **2 VERIFIED**, **109 PARTIAL_EVIDENCE** and **31 OPEN_GAP** criteria. This is a criterion-level evidence count, not a percentage of completed implementation. The two verified criteria are SEC-AT-020 (record-specific permissions) and SEC-AT-133 (account/role creation cannot bypass the 10,000-person cap).

New partial evidence has been recorded for sign-in throttling (SEC-AT-039), emergency override lifecycle and hidden-truth/audit preservation (SEC-AT-027/028), configured strong-auth enforcement (SEC-AT-042), environment secret handling and disposable test isolation (SEC-AT-044/047/105), and BP30 governance/emergency change traceability (SEC-AT-098/101). Each remains partial where durable provider controls, production configuration, complete domain coverage or downstream enforcement are missing.

BP42 focused verification #48784771382 completed SUCCESS. BP42 focused disposable PostgreSQL acceptance #48784572483 completed SUCCESS. The broader PKG-001 workflow #48783813640 passed its BP06 population-cap step but later failed in a separate BP10 NPC patrol authorization integration test; it is not recorded as a successful full run.

**Release decision:** BP42 remains PARTIAL / NOT VERIFIED. No production Neon migration, data write, credential change or production deployment was performed as part of these BP42 changes. The remaining 31 open gaps and 109 partial criteria must be implemented or fully evidenced and tested before production release or VERIFIED status.


## 140. BP42-AT-03/10/13 — configured sensitive-action step-up evidence — 2026-12-11

SEC-AT-087 now has PARTIAL_EVIDENCE from the configured step-up gate recorded in section 136. The same strong-session requirement protects any sensitive action explicitly placed in the step-up action set; a valid permission grant alone does not allow a standard-strength session to proceed. Positive/negative authorization and persisted PostgreSQL session-strength tests passed in BP42 focused verification #48784433307 and disposable PostgreSQL acceptance #48784572483.

A confirmation UI and a complete approved production action list are still absent, so this criterion is not VERIFIED.


## 141. BP42 ledger count update — 2026-12-11

Following the sensitive-action step-up evidence, the 142-row ledger now records **2 VERIFIED**, **110 PARTIAL_EVIDENCE** and **30 OPEN_GAP**. SEC-AT-087 is now partial alongside SEC-AT-042; the step-up authorization gate is implemented and tested, but no end-user challenge route or production action list exists. BP42 remains PARTIAL / NOT VERIFIED.


## 142. BP42-AT-08/13/14 — external-delivery fixture isolation regression — 2026-12-11

A BP41 in-memory notification fixture test now blocks socket connection methods while exercising delivery-state recording. This verifies that the tested fixture records a provider receipt/status without opening an outbound network connection. BP41 focused verification #48785429221 completed SUCCESS on commit 2dadb3dac609647607b3aac107b4086634ac1881.

**Limitations:** this is one fixture path only. It does not establish isolation for every test fixture, browser/player-facing surface or separately deployed external delivery adapter. SEC-AT-138 remains PARTIAL_EVIDENCE.


## 143. BP42-AT-14 — broad access-path regression coverage — 2026-12-11

SEC-AT-120 now has PARTIAL_EVIDENCE from the 85-step BP42 focused suite. The suite exercises positive, negative and boundary cases across session validity, principal binding, role/grant revocation, explicit deny precedence, field-level redaction, hidden-truth protection, player output routes, browser storage/download surfaces, audit review and cross-division protected readers. BP42 focused verification #48784771382 completed SUCCESS.

**Limitations:** this is not a complete inventory of every access path across all 44 divisions, nor does it map every path to its own positive, negative and boundary test. A complete route/consumer matrix and remaining domain tests are still required; SEC-AT-120 remains PARTIAL_EVIDENCE.


## 144. BP42-AT-12/14 — historical audit survives policy-version replacement — 2026-12-11

SEC-AT-137 now has PARTIAL_EVIDENCE. The disposable PostgreSQL test writes an audit decision under an immutable policy version, deactivates that version, activates a replacement, and proves the old audit row still references the old version. The test also confirms that the old policy version cannot be deleted. BP42 focused disposable PostgreSQL acceptance #48785701318 completed SUCCESS on commit 9bd6b96bb43168da853445ddc822c5105e71156b.

**Limitations:** the test covers version replacement and historical audit retention, not a complete production policy deployment rollback/restore transaction with a separately committed rollback audit event. SEC-AT-137 remains PARTIAL_EVIDENCE.


## 145. BP42 ledger count update — 2026-12-11

The 142-criterion ledger now records **2 VERIFIED**, **113 PARTIAL_EVIDENCE** and **27 OPEN_GAP**. New partial evidence has been added for notification fixture isolation (SEC-AT-138), broad access-path regression coverage (SEC-AT-120), and policy-version audit retention (SEC-AT-137). None of these changes establishes BP42 completion; the remaining open gaps and partial controls still require implementation, complete evidence and final integrated verification.


## 146. BP42-AT-04/10/11/13 — upload, download and media route boundary — 2026-12-11

The current player API route inventory exposes no upload, download, export, attachment, media, thumbnail, OCR, transcript or caption routes. Browser-output tests also block unapproved browser persistence/export surfaces such as object URLs, downloads, print, clipboard and sharing. The route and browser boundary tests passed in BP42 focused verification #48784771382.

SEC-AT-071, SEC-AT-084 and SEC-AT-085 are recorded as PARTIAL_EVIDENCE, not VERIFIED. The absence of these features avoids an unprotected current player route, but does not implement media/upload/download handling. External storage, CDN, signed URL and generated-output paths still require a complete inventory before any such feature is enabled.


## 147. BP42-AT-02/07/13 — session and role revocation rechecks — 2026-12-11

SEC-AT-031 now has PARTIAL_EVIDENCE. The PostgreSQL session/grant adapters recheck principal status, policy status and current role assignments during authorization; tests prove role revocation and inactive policy affect an existing session, and inactive principals cannot receive new sessions. BP42 focused disposable PostgreSQL acceptance #48785701318 completed SUCCESS.

**Limitations:** there is still no integrated personnel lifecycle event bridge that recalculates BP42 principal roles and revokes sessions for every transfer, suspension, leave, separation and retirement transition. This criterion remains PARTIAL_EVIDENCE.


## 148. BP42-AT-04/10/13 — unauthenticated map/spatial search is disabled — 2026-12-11

SEC-AT-065 now has PARTIAL_EVIDENCE. The legacy geography search endpoint is retired and returns 503; the BP04 direct property/address/access-point search route also returns 503 until a trusted BP42 session and authorization adapter is connected. Both apply private/no-store response headers. The route/output regressions passed in BP42 focused verification #48784771382.

**Limitations:** this demonstrates fail-closed blocking of direct unauthenticated search, not complete field-level protection for every authenticated map/spatial consumer or every address/location representation. SEC-AT-065 remains PARTIAL_EVIDENCE.


## 149. BP42-AT-04/10/13 — relationship graph authorization adapter — 2026-12-11

SEC-AT-064 now has PARTIAL_EVIDENCE. The BP36 PostgreSQL authorization adapter binds player and NPC Director actor references to verified BP42 principals and passes the requested resource/action/purpose to the central grant provider. BP42 also supports field-level authorization for labels/fields. BP42 focused verification #48784771382 passed the BP36 authorization and field-projection tests.

**Limitations:** no end-to-end relationship graph consumer test currently proves that every node, edge and label is filtered independently across a complete graph. SEC-AT-064 remains PARTIAL_EVIDENCE.


## 150. BP42-AT-10/13 — no-store player output and immediate grant rechecks — 2026-12-11

SEC-AT-067 and SEC-AT-068 now have PARTIAL_EVIDENCE. The inspected player/API surfaces apply private/no-store headers, and browser-output tests reject persistent client output. The PostgreSQL authorization adapters re-read current principal, session, role and grant state for each decision; the disposable PostgreSQL test proves role revocation affects an existing session immediately. BP42 focused verification #48784771382 and BP42 focused disposable PostgreSQL acceptance #48785701318 passed.

**Limitations:** this does not inventory or prove partitioning/invalidation for every external CDN, proxy, application or derived-data cache. Both criteria remain PARTIAL_EVIDENCE.


## 151. BP42-AT-12 — metadata-only audit health alerts — 2026-12-11

SEC-AT-094 now has PARTIAL_EVIDENCE. The authorized audit monitor computes metadata-only alerts for an empty, stale or future-dated audit stream and for a denial count above an explicitly supplied threshold. The notifier receives only alert codes and aggregate counts/timestamps, not audit rows, credentials or protected payloads. Tests cover threshold validation, alert generation, healthy no-alert behavior and delivery failure. BP42 focused verification #48784771382 passed the audit review/monitoring suite.

**Limitations:** there is no verified production scheduler or alert destination, and the current taxonomy does not distinguish confirmed compromise, suspicious activity and routine operational failure. SEC-AT-094 remains PARTIAL_EVIDENCE.


## 152. BP42-AT-12 — security incident response lifecycle reference — 2026-12-11

SEC-AT-095 now has PARTIAL_EVIDENCE. A metadata-only incident lifecycle model records discovery, containment, recovery and independent review. Each phase requires an attributable actor, monotonic tick, unique event ID, reason and evidence reference; invalid phase order, duplicate events, backdating and self-review fail closed. BP42 focused verification #48786976331 completed SUCCESS after correcting the initial event tick guard.

**Limitations:** the lifecycle is in-memory and is not yet persisted to PostgreSQL, connected to the audit-alert ingestion pipeline, or scheduled as a production response workflow. SEC-AT-095 remains PARTIAL_EVIDENCE.


## 153. BP42-AT-12/13 — checkpoint artifact access and integrity tests — 2026-12-11

SEC-AT-106 now has PARTIAL_EVIDENCE. The BP39 checkpoint/recovery tables and capture/validation functions are revoked from PUBLIC, and the disposable PostgreSQL acceptance proves ordinary game roles cannot read the artifact tables or execute the functions. The same test deliberately corrupts a checkpoint manifest digest and confirms the manifest-identity integrity gate fails. PKG-001 disposable PostgreSQL validation #48787470452 step 30 completed SUCCESS.

**Limitations:** the manifest currently uses MD5, there is no separately verified least-privileged backup operator role, and actual backup object storage, encryption and provider-level artifact ACLs are not verified. SEC-AT-106 remains PARTIAL_EVIDENCE.


## 154. BP42 ledger count update — 2026-12-11

The latest 142-row acceptance ledger records **2 VERIFIED**, **124 PARTIAL_EVIDENCE** and **16 OPEN_GAP**. SEC-AT-095 now has a tested incident lifecycle reference model, and SEC-AT-106 has a passing checkpoint-artifact ACL/tamper-detection acceptance step. Both remain partial because durable incident persistence and production backup artifact controls are not complete.
