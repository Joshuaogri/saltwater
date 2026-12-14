# BP-30 — Department Governance

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Status:** COMPLETE — compact single-player gameplay scope
**Automated verification:** PASSED — BP30 governance domain and player-interface tests, plus compile, in GitHub Actions run `48556359416`

## Simple operating model

BP30 records institutional decisions that grant, approve, suspend or revoke governance direction. It does not run a second government simulator. The player is the only human player; the NPC Director controls all NPC officeholders and institutional actors.

## Ownership

- BP01 owns sovereign canon.
- BP04 owns canonical organisations and premises.
- BP05–BP08 own police organisation, personnel, appointments and staffing.
- BP12 owns operational incident command.
- BP31 owns complaints, misconduct investigations and discipline.
- BP34 owns financial transactions.
- BP37 owns simulation time.
- BP38/BP39 own future durable records and persistence.
- BP42 enforces access permissions.

## Compact workflow

1. Record a decision with a type, scope, authority reference, status and effective in-game tick.
2. Supported initial outcomes: APPROVED, APPROVED_WITH_CONDITIONS, REFUSED or DEFERRED.
3. An authorised later action may suspend, reactivate or revoke an eligible decision.
4. Operational divisions consume the decision reference and perform their own work.

## Rules

- A governance approval is not proof that an operational task was completed.
- BP30 never edits personnel, incidents, cases, discipline or financial ledgers.
- Refused, deferred, suspended and revoked decisions are not active.
- Revoked decisions cannot be reactivated.
- All actions preserve event history, NPC/player attribution and monotonic simulation ticks.
- No hidden-truth access, off-screen progression, real-world identity checks or media.
- Existing BP30 authority-grant and institutional-agreement database proposals remain reference designs only; this work performs no migration or Neon write.
- No Neon writes or database persistence in this compact runtime baseline.


## Independent approval and execution control

The BP30 durable authority proposal now provides two distinct decision paths:

- `decision_authorises(...)` retains the existing approval/holder contract for established consumers.
- `decision_execution_authorises(...)` is the separate execution contract for restricted actions that require separation of duties. It requires the governance decision's proposer, approver and executor to be three different references; the approved decision and executor grant must match the exact action, scope and effective tick; and the grant must not be expired, suspended or revoked.

The runtime adapter `PostgresBP30AuthorityResolver.require_independent_execution(...)` invokes this database function on each request and fails closed on denial or database error. Disposable SQL acceptance covers a valid independent executor, denial of proposer/approver execution, denial of a self-approved decision, exact scope/action matching, and game-role execute privileges. PKG-001 run [48358576366](https://github.com/Joshuaogri/saltwater/actions/runs/48358576366) completed the relevant BP30 database acceptance step successfully; final workflow conclusion remains pending at the time of this note. The BP07 service-credit authority acceptance also passed in the same run.

This is an additive BP30 governance contract, not proof that every restricted operation uses it. Existing BP30 consumers continue using their established authority contract unless explicitly wired to the independent-execution resolver. The proposal is exercised only in disposable PostgreSQL CI; it has not been applied to production Neon.

## BP07 promotion review service — NPC-only operating rule

BP30 supplies the independent review interface required by BP07 §33. It is a bounded in-game governance service, not a second government simulator.

- **Notice and filing:** the original BP07 decision must have a confidential notice reference and delivery tick. The affected candidate may file within 10 in-game calendar days of notice delivery. BP37 converts that calendar deadline to an absolute simulation tick; a late filing is rejected. The NPC Director may file for an NPC candidate. Only the player may request review of the player's own decision.
- **Determination:** the independent reviewer should issue a reasoned determination within 15 in-game calendar days after filing. BP37 supplies the absolute deadline tick; an overdue case remains pending and does not silently change the promotion decision.
- **Reviewer:** the NPC Director appoints an NPC reviewer who was not the candidate, original panel member, board secretary, candidate advocate or materially involved/conflicted participant. If no independent reviewer is available, the case remains deferred until one is appointed.
- **Grounds:** material procedural error; misapplication of policy; material factual/evidential error; bias/conflict; unreasoned or irrational outcome; or new material evidence. Disagreement with a properly reasoned comparative judgement alone is insufficient.
- **Stay:** filing does not automatically stay a promotion. An authorised, reasoned, time-limited stay may be ordered where a material error could cause irreversible or unfair consequences. It must expire no later than the review determination deadline unless a fresh BP30 authority decision extends it.
- **Remedies:** uphold; correct a record/procedural error; remit to a newly constituted unconflicted Board; or substitute an outcome only where BP30 expressly delegates that power. The review service never writes rank, post, qualification, unit membership or access records itself.
- **Finality and escalation:** one independent internal review is the normal final route. A later challenge is accepted only for genuinely new material evidence or a material defect in the review itself, as a new BP30 case with a different reviewer and fresh authority. It is not a second attempt to argue the same merits.
- **Handover:** an outcome requiring downstream action is not closed until each affected owner acknowledges its linked reference. The supported owner set is BP05 (promotion/post decision), BP06 (personnel service dossier), BP08 (unit membership/roster), BP32 (qualification state), BP42 (access boundary) and BP44 (change/evidence record). Only affected owners are required for a given remedy.
- **Player/NPC boundary:** all institutional participants are NPCs. The NPC Director administers NPC requests, reviewer appointments, notices and owner acknowledgements. The player remains the only human-controlled actor and may initiate only their own review.

The compact runtime in `runtime/bp30_governance.py` provides the in-memory game interface. Durable review filing, stay, determination and owner acknowledgements reuse the existing confidential `sw_police.career_promotion_panel_record` ledger, BP30 `decision_authorises(...)` and BP42 audited session reader through proposal `0270_bp07_promotion_review_persistence.sql`. No duplicate review, promotion or personnel ledger is created. PKG-001 disposable acceptance [48177394038](https://github.com/Joshuaogri/saltwater/actions/runs/48177394038) passed the full BP07 review, stay, determination, owner handover, tie-deferral and review-gated closure acceptance. BP41 in-game notices and recipient acknowledgements are integrated and tested in fast-feedback job [147870947892](https://github.com/Joshuaogri/saltwater/actions/runs/48177394003/job/147870947892). The BP41 provider receipt remains in-memory; a transactional delivery-to-review/cross-owner outbox is still a release gate. This is disposable QA evidence only; no production Neon migration was applied. The same NPC workflow uses the existing BP41 `NotificationReportService` for idempotent in-game candidate notices and affected-owner handover notifications; delivery and recipient acknowledgement are separate states. Notification IDs are retained as references in the BP30/BP42 review record. The provider receipt itself remains in the compact in-memory notification service, not a durable notification database.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.

## Player-facing compact governance workflow

The existing BP30 decision runtime is now connected to the text-first player interface through the `governance` command. Institutional decisions are recorded by NPC Director officeholders; this does not give the player control of NPC government roles.

- `governance list` — list decisions.
- `governance record <decision-id> <type> <scope-ref> <APPROVED|APPROVED_WITH_CONDITIONS|REFUSED|DEFERRED> <authority-ref> "<reason>"` — record an NPC-led decision.
- `governance show <decision-id>` — inspect the decision and event history, including whether it is active.
- `governance status <decision-id> <new-status> <authority-ref> "<reason>"` — suspend, reactivate an eligible suspended decision, or revoke; revoked decisions cannot be reactivated.

The player interface reuses `runtime/bp30_governance.py`; decisions are held in the game session and advance the existing simulation clock. The existing BP30 authority-gate, delegation and BP07 review domain functions remain in place and are covered by the existing BP30 domain tests. No new database, service or Neon write was introduced.

Focused verification run `48556359416` passed compilation, `tests.pkg001.test_bp30_governance` and `tests.pkg001.test_bp30_player_interface`. This completion is limited to the compact playable scope: it does not claim durable restart persistence, complete implementation of every proposed institutional-agreement database feature, or universal wiring of the independent-execution resolver to every restricted operation. Those remain outside this compact gameplay completion.
