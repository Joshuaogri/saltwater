"""Pinned BP07 upstream contract set.

Only the exact source-interface set below is supported. Missing, added or changed
owner contracts fail closed; there is no implicit compatibility with mixed releases.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Mapping, Sequence


BP07_DEPENDENCY_MATRIX_VERSION = "BP07-DEPENDENCIES-v2"


@dataclass(frozen=True, slots=True)
class DependencyContract:
    owner: str
    source_refs: tuple[str, ...]
    database_interfaces: tuple[str, ...]
    runtime_interfaces: tuple[str, ...]
    direction: str
    write_boundary: str


BP07_DEPENDENCY_CONTRACTS: tuple[DependencyContract, ...] = (
    DependencyContract(
        "BP05",
        ("db/proposals/0042_bp05_command_succession_and_acting_command.sql",
         "db/proposals/0055_bp05_chief_term_ledger.sql",
         "db/proposals/0056_bp05_chief_term_lifecycle_writer.sql",
         "db/proposals/0261_bp05_chief_position_qualification_policy.sql"),
        ("sw_police.rank_definition", "sw_police.authorised_post",
         "sw_police.chief_term", "sw_police.chief_term_event",
         "sw_police.acting_command_appointment"),
        (),
        "read",
        "BP05 alone changes rank/post/establishment policy",
    ),
    DependencyContract(
        "BP06",
        ("db/proposals/0024_bp06_personnel_service_records.sql",
         "db/proposals/0071_bp06_temporal_personnel_reporting_readers.sql",
         "db/proposals/0211_bp06_controlled_rehire_service_appointment.sql"),
        ("sw_police.personnel", "sw_police.personnel_service_engagement",
         "sw_police.personnel_service_current"),
        (),
        "read-and-refer",
        "BP06 alone changes personnel identity and authoritative service facts",
    ),
    DependencyContract(
        "BP08",
        ("db/proposals/0048_bp08_effective_unit_membership.sql",
         "db/proposals/0070_bp08_temporal_post_ownership_readers.sql",
         "db/proposals/0122_bp08_bp42_protected_unit_roster_reader.sql",
         "db/proposals/0241_bp08_controlled_unit_deployment_orders.sql"),
        ("sw_police.unit_membership", "sw_police.unit_roster_at_tick(uuid,text,bigint)"),
        (),
        "read-and-refer",
        "BP08 alone changes unit membership, deployment and roster state",
    ),
    DependencyContract(
        "BP09",
        ("db/proposals/0160_bp09_vehicle_fleet_operations.sql",
         "db/proposals/0185_bp11_bp09_vehicle_dispatch_readiness_gate.sql"),
        ("sw_police.vehicle_profile", "sw_police.vehicle_dispatch_readiness"),
        (),
        "read-and-refer",
        "BP09 alone changes vehicles, assets and resource readiness",
    ),
    DependencyContract(
        "BP30",
        ("db/proposals/0061_bp30_governance_authority_records.sql",),
        ("sw_governance.decision_authorises(text,text,text,text,text,bigint)",),
        (),
        "authority-query",
        "BP30 alone issues/revokes delegations and governance decisions",
    ),
    DependencyContract(
        "BP31",
        ("db/domain-migrations/bp31/0001_bp31_minimum_professional_standards_interface.sql",
         "db/domain-migrations/bp31/0002_bp31_bp07_finding_reader_grant.sql"),
        ("sw_professional_standards.bp31_downstream_finding_reference",),
        (),
        "eligibility-query",
        "BP31 alone owns findings and downstream professional-standards references",
    ),
    DependencyContract(
        "BP32",
        ("db/proposals/0145_bp32_qualification_award_authority_gate.sql",
         "db/proposals/0146_bp32_controlled_qualification_definition_and_award.sql",
         "db/proposals/0147_bp32_exact_award_to_bp06_binding.sql",
         "db/proposals/0148_bp32_publish_award_to_bp06.sql",
         "db/proposals/0149_bp32_assessment_outcome_evidence_gate.sql",
         "db/proposals/0150_bp32_assessment_authority_gate.sql"),
        ("sw_training.qualification_definition",
         "sw_training.qualification_definition_read",
         "sw_training.publish_qualification_award_to_bp06(text,text,text)"),
        (),
        "read-and-refer",
        "BP32 alone defines qualifications, assessments and awards",
    ),
    DependencyContract(
        "BP37",
        ("db/proposals/0057_bp37_temporal_configuration_persistence.sql",
         "db/proposals/0113_bp37_world_date_at_tick_reader.sql"),
        ("sw_runtime.active_temporal_configuration",
         "sw_runtime.world_date_at_tick(bigint)"),
        (),
        "date-query",
        "BP37 alone owns calendar configuration, activation and tick-to-date resolution",
    ),
    DependencyContract(
        "BP41",
        ("runtime/bp41_notifications_reporting.py",),
        (),
        ("NotificationReportService", "create_notification", "record_delivery", "interact"),
        "notification-request",
        "BP41 alone owns notification content, delivery and provider receipts",
    ),
    DependencyContract(
        "BP42",
        ("db/proposals/0042_actor_session_authorization.sql",
         "db/migrations/0072_bp42_decision_scoped_permission_reader.sql"),
        ("sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)",
         "sw_police.career_promotion_panel_record_for_session(uuid,uuid,text)"),
        (),
        "protected-read",
        "BP42 alone owns session permissions and audited confidential access",
    ),
    DependencyContract(
        "BP44",
        ("runtime/bp44_change_control.py",),
        (),
        ("BP44ControlRegister", "approve", "mark_released"),
        "release-approval",
        "BP44 alone approves blueprint release; BP07 cannot self-approve",
    ),
)


def validate_bp07_dependency_versions(
    observed_source_refs: Mapping[str, Sequence[str]],
) -> tuple[DependencyContract, ...]:
    """Require an exact, pinned dependency tuple; unknown/mixed versions fail closed."""
    expected = {contract.owner: contract.source_refs for contract in BP07_DEPENDENCY_CONTRACTS}
    if set(observed_source_refs) != set(expected):
        missing = sorted(set(expected) - set(observed_source_refs))
        extra = sorted(set(observed_source_refs) - set(expected))
        raise ValueError(f"BP07 dependency owner set mismatch; missing={missing}, extra={extra}")
    for owner, required in expected.items():
        observed = tuple(observed_source_refs[owner])
        if observed != required:
            raise ValueError(
                f"BP07 {owner} dependency version mismatch: expected {required}, got {observed}"
            )
    return BP07_DEPENDENCY_CONTRACTS
