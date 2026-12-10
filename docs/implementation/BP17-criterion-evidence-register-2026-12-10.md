# BP17 — streamlined criterion evidence register

**Branch:** `main`  
**Formal denominator:** 12 criteria (BP17–BP44 streamlined catalogue)  
**Disposition:** **12/12 VERIFIED FOR THE COMPACT PLAYABLE SCOPE**  
**Implementation rule:** retain existing working code; use existing BP03/BP04/BP30/BP38/BP39/BP40/BP41/BP42 owner interfaces; do not add new mechanisms or expand the catalogue.

| Criterion | Result | Implementation and passing evidence |
|---|---|---|
| BP17-AT-01 Canonical participant link | PASS | Participant records store BP03 person references and BP15 case references only; no local person or case entity is created. `test_person_and_case_are_references_not_duplicate_records`. BP03 retains identity resolution and population ownership. |
| BP17-AT-02 Multiple independent roles | PASS | A person can hold distinct victim/witness roles in the same case; duplicate equivalent active roles are rejected. `test_victim_and_witness_roles_can_coexist`, `test_no_duplicate_equivalent_role`. |
| BP17-AT-03 Neutral role semantics | PASS | Role labels do not establish guilt, credibility or cooperation; refusal and declined needs assessment remain neutral states. `test_contact_refusal_is_recorded_without_inference`, `test_needs_unknown_and_declined_are_distinct`. |
| BP17-AT-04 Role lifecycle and correction | PASS | Guarded proposed/active/disputed/withdrawn/mistaken/ended/reopened transitions preserve the prior immutable record and append actor, tick and reason. `test_role_status_preserves_history`; BP17 lifecycle adapter covered by the BP16 specialist-bridge regression group. |
| BP17-AT-05 Safe contact | PASS | Contact details are restricted references, not raw phone/email/address values. Verification state, allowed methods and expiry tick are retained; VERIFIED requires a restricted reference. `test_contact_uses_restricted_reference_not_raw_value`, `test_verified_contact_requires_restricted_contact_reference`, `test_contact_record_carries_purpose_channel_authority_and_expiry`. |
| BP17-AT-06 Contact history | PASS | Contact events retain actor, purpose, authority, channel, simulation tick, outcome, source and exact source version. Refusal remains a neutral recorded outcome. `test_contact_record_carries_purpose_channel_authority_and_expiry`, `test_contact_refusal_is_recorded_without_inference`. |
| BP17-AT-07 Needs and accessibility | PASS | Needs records distinguish NOT_ASSESSED, ASSESSED_NONE, NEEDS_RECORDED and DECLINED, and retain category, detail, source, source version and attribution (participant/professional/third party). `test_need_details_preserve_attribution_and_source`, `test_needs_unknown_and_declined_are_distinct`. |
| BP17-AT-08 Safeguarding and risk | PASS | Concerns retain basis, uncertainty, source, source version, authority and an attributed review/mitigation/referral/closure lifecycle. `test_safeguarding_concern_requires_source_authority_and_keeps_uncertainty`; BP17 lifecycle adapter regression passed. |
| BP17-AT-09 Support referrals | PASS | Referrals retain BP04 provider references, BP30 authority references, consent, minimum disclosure references, send/delivery/acknowledgement/acceptance/decline/completion states and outcome. Pending consent cannot be sent. `test_support_referral_tracks_consent_disclosure_and_provider_outcome`, `test_pending_referral_consent_must_be_resolved_before_delivery`; BP17 lifecycle adapter regression passed. |
| BP17-AT-10 Source integrity | PASS | Participant source references retain exact versions; role, contact, needs and safeguarding events preserve source provenance. Typed participant snapshots round-trip with nested needs, safeguarding, referrals and confidentiality state. `test_source_links_retain_exact_version`, `test_bp17_typed_owner_snapshot_round_trips_all_participant_history`. |
| BP17-AT-11 Confidentiality and player agency | PASS | Restricted/sealed BP17 owner records require the additional BP42 participant-confidential read purpose; ordinary owner-read permission is insufficient. BP17 stores no generator culprit/truth field and does not create unsolicited investigative advice. Disposable PostgreSQL integration verified denial and authorised retrieval. |
| BP17-AT-12 Persistence and evidence | PASS | BP17 typed owner records are persisted through the existing append-only PostgreSQL specialist-owner store, with versioned restore and source-version preservation. The BP17 persistence/confidentiality scenario passed within `test_bp16_postgres_integration` in PKG-001 run [48515892427](https://github.com/Joshuaogri/saltwater/actions/runs/48515892427), step **Verify BP16 end-to-end case-linked PostgreSQL persistence**. Focused fast-feedback run [48515224439](https://github.com/Joshuaogri/saltwater/actions/runs/48515224439) passed. |

## Completion decision

**BP17: VERIFIED — 12/12 criteria for the compact single-player game scope.**

The 12-item catalogue is the formal sign-off denominator; the former 125 VIC-AT rows remain traceability material, not 125 additional release gates. BP03 retains identity and population; BP04 owns providers; BP30 owns authority; BP38/BP39 own canonical records and recovery; BP40/BP41/BP42 own shared interface, notification and permission enforcement. BP17 consumes these existing references and interfaces rather than duplicating those systems.

**Neon:** no production write, migration, seed or import performed.
