"""Catalogue for the additional Saltwater NPC-ACT-2001–4000 game actions.

The catalogue contains 20 fictional game domains, ten base operations per
domain, and ten context variants per operation. Only variants with a verified
canonical blueprint owner are enabled; other variants remain unavailable
rather than receiving generic activity outcomes. One tick is the event-engine
hand-off delay, not a claim about real elapsed work time.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Iterable
import json

# These actions start canonical BP10 field activities; they do not complete them.
POLICE_PATROL_ACTIVITY_TYPES = {
    "Check assigned patrol beat": "general_patrol",
    "Inspect a reported hotspot": "directed_patrol",
    "Conduct a directed patrol": "directed_patrol",
    "Respond to a priority call": "incident_response",
    "Complete a welfare check": "welfare_check",
    "Check a repeat-call address": "directed_patrol",
    "Speak with a local business": "public_contact",
    "Review a patrol handover": "general_patrol",
    "Record a street-level concern": "public_contact",
    "Request supervisory guidance": "assistance",
}

POLICE_RESPONSE_TRANSITIONS = {
    "Acknowledge a dispatched incident": ("issued", "acknowledge", "acknowledged"),
    "Update dispatch on progress": ("acknowledged", "mobilise", "mobilising"),
}

@dataclass(frozen=True, slots=True)
class NPCActionExtensionDefinition:
    action_id: str
    domain: str
    name: str
    eligible_roles: tuple[str, ...]
    operational_object: str
    prerequisites: tuple[str, ...]
    outcome_handler: str
    base_action: str
    context: str
    duration_ticks: int = 1
    source_status: str = "proposal_source"
    runtime_status: str = "not_implemented"

_SOURCE = json.loads("{\"domains\":[{\"domain\":\"police_patrol\",\"role\":\"police_officer\",\"eligibility\":\"authorised_police_patrol_task_available\",\"handler\":\"saltwater_police_patrol_outcome\",\"actions\":[[\"Check assigned patrol beat\",\"patrol beat\"],[\"Inspect a reported hotspot\",\"hotspot\"],[\"Conduct a directed patrol\",\"location\"],[\"Respond to a priority call\",\"dispatch call\"],[\"Complete a welfare check\",\"person welfare request\"],[\"Check a repeat-call address\",\"property\"],[\"Speak with a local business\",\"business premises\"],[\"Review a patrol handover\",\"open patrol task\"],[\"Record a street-level concern\",\"public concern\"],[\"Request supervisory guidance\",\"operational decision\"]]},{\"domain\":\"police_response\",\"role\":\"police_officer\",\"eligibility\":\"authorised_police_response_task_available\",\"handler\":\"saltwater_police_response_outcome\",\"actions\":[[\"Acknowledge a dispatched incident\",\"incident\"],[\"Assess immediate scene risks\",\"incident scene\"],[\"Establish a safe perimeter\",\"incident scene\"],[\"Separate involved parties\",\"incident parties\"],[\"Identify vulnerable people\",\"person at scene\"],[\"Request specialist assistance\",\"incident\"],[\"Preserve an incident timeline\",\"incident record\"],[\"Update dispatch on progress\",\"radio update\"],[\"Transfer scene responsibility\",\"incident command\"],[\"Complete a response debrief\",\"closed response\"]]},{\"domain\":\"investigations\",\"role\":\"police_officer\",\"eligibility\":\"authorised_investigations_task_available\",\"handler\":\"saltwater_investigations_outcome\",\"actions\":[[\"Review an assigned case\",\"case file\"],[\"Build an event chronology\",\"case timeline\"],[\"Identify an investigative lead\",\"case lead\"],[\"Arrange a witness interview\",\"witness\"],[\"Conduct a suspect interview\",\"suspect\"],[\"Review an evidence submission\",\"evidence item\"],[\"Request a forensic examination\",\"exhibit\"],[\"Prepare a warrant application\",\"investigative grounds\"],[\"Conduct an authorised follow-up\",\"case action\"],[\"Submit an investigative update\",\"case file\"]]},{\"domain\":\"dispatch_911\",\"role\":\"police_officer\",\"eligibility\":\"authorised_dispatch_911_task_available\",\"handler\":\"saltwater_dispatch_911_outcome\",\"actions\":[[\"Receive an emergency call\",\"incoming call\"],[\"Clarify caller location\",\"caller location\"],[\"Classify call urgency\",\"incident report\"],[\"Create a dispatch record\",\"call record\"],[\"Assign an available unit\",\"response unit\"],[\"Update unit status\",\"response unit\"],[\"Relay a safety warning\",\"field unit\"],[\"Escalate a developing incident\",\"incident\"],[\"Coordinate multiple responding units\",\"multi-unit incident\"],[\"Close a completed call record\",\"dispatch record\"]]},{\"domain\":\"traffic_roads\",\"role\":\"police_officer\",\"eligibility\":\"authorised_traffic_roads_task_available\",\"handler\":\"saltwater_traffic_roads_outcome\",\"actions\":[[\"Assess a reported road hazard\",\"road segment\"],[\"Attend a road collision\",\"collision\"],[\"Manage a temporary traffic hold\",\"junction\"],[\"Document a traffic offence\",\"roadside stop\"],[\"Assist a stranded motorist\",\"vehicle\"],[\"Check a vehicle obstruction\",\"parked vehicle\"],[\"Coordinate a road closure request\",\"road closure\"],[\"Inspect a school travel concern\",\"school frontage\"],[\"Report damaged road signage\",\"road sign\"],[\"Reopen a cleared road section\",\"road segment\"]]},{\"domain\":\"custody\",\"role\":\"police_officer\",\"eligibility\":\"authorised_custody_task_available\",\"handler\":\"saltwater_custody_outcome\",\"actions\":[[\"Verify arrest documentation\",\"arrest record\"],[\"Complete a custody risk review\",\"detainee\"],[\"Record property on detention\",\"detainee property\"],[\"Arrange a detainee welfare check\",\"detainee\"],[\"Record legal representative request\",\"detainee request\"],[\"Review detention time limit\",\"custody clock\"],[\"Arrange an authorised interview\",\"detainee interview\"],[\"Record a custody movement\",\"custody location\"],[\"Prepare a release checklist\",\"release decision\"],[\"Complete a custody handover\",\"custody record\"]]},{\"domain\":\"court_justice\",\"role\":\"justice_official\",\"eligibility\":\"authorised_court_justice_task_available\",\"handler\":\"saltwater_court_justice_outcome\",\"actions\":[[\"Register a prosecution referral\",\"case referral\"],[\"Check a court filing\",\"court filing\"],[\"Schedule a case hearing\",\"case\"],[\"Issue an authorised court notice\",\"court direction\"],[\"Record a bail condition\",\"bail order\"],[\"Check compliance with a court order\",\"court order\"],[\"Prepare a hearing bundle\",\"hearing\"],[\"Record a judicial decision\",\"judgment\"],[\"Notify parties of a listing change\",\"hearing\"],[\"Close a concluded court matter\",\"court case\"]]},{\"domain\":\"port_maritime\",\"role\":\"employed\",\"eligibility\":\"authorised_port_maritime_task_available\",\"handler\":\"saltwater_port_maritime_outcome\",\"actions\":[[\"Verify a vessel arrival notice\",\"vessel call\"],[\"Allocate a berth request\",\"berth request\"],[\"Check a cargo manifest\",\"cargo manifest\"],[\"Inspect a container seal\",\"container\"],[\"Record cargo damage\",\"cargo consignment\"],[\"Coordinate pilotage availability\",\"vessel movement\"],[\"Arrange tug assistance\",\"vessel movement\"],[\"Record a berth safety issue\",\"berth\"],[\"Coordinate vessel departure clearance\",\"vessel departure\"],[\"Report a port operating delay\",\"port operation\"]]},{\"domain\":\"customs_border\",\"role\":\"employed\",\"eligibility\":\"authorised_customs_border_task_available\",\"handler\":\"saltwater_customs_border_outcome\",\"actions\":[[\"Review an import declaration\",\"import entry\"],[\"Review an export declaration\",\"export entry\"],[\"Match cargo to declaration\",\"cargo consignment\"],[\"Verify a certificate of origin\",\"origin document\"],[\"Refer a declaration discrepancy\",\"customs entry\"],[\"Record an inspection result\",\"customs inspection\"],[\"Check a controlled-goods permit\",\"permit\"],[\"Record a customs hold\",\"consignment\"],[\"Process an authorised cargo release\",\"release instruction\"],[\"Escalate a border-control concern\",\"border case\"]]},{\"domain\":\"logistics_warehousing\",\"role\":\"employed\",\"eligibility\":\"authorised_logistics_warehousing_task_available\",\"handler\":\"saltwater_logistics_warehousing_outcome\",\"actions\":[[\"Receive an inbound consignment\",\"delivery\"],[\"Assign a warehouse bay\",\"consignment\"],[\"Reconcile a stock discrepancy\",\"stock line\"],[\"Prepare an outbound shipment\",\"shipment\"],[\"Record a damaged pallet\",\"pallet\"],[\"Schedule a vehicle loading slot\",\"vehicle\"],[\"Confirm proof of delivery\",\"delivery\"],[\"Reconcile a delayed shipment\",\"shipment\"],[\"Perform a cycle count\",\"storage location\"],[\"Report a cold-chain exception\",\"temperature-controlled consignment\"]]},{\"domain\":\"utilities_energy\",\"role\":\"employed\",\"eligibility\":\"authorised_utilities_energy_task_available\",\"handler\":\"saltwater_utilities_energy_outcome\",\"actions\":[[\"Log a power outage report\",\"service area\"],[\"Assess a utility fault\",\"network asset\"],[\"Dispatch a repair crew\",\"fault ticket\"],[\"Record a planned maintenance task\",\"utility asset\"],[\"Inspect an substations access issue\",\"substation\"],[\"Verify a restoration update\",\"service interruption\"],[\"Notify affected premises\",\"outage\"],[\"Escalate a critical service failure\",\"utility incident\"],[\"Record a water-supply complaint\",\"service address\"],[\"Close a verified repair ticket\",\"fault ticket\"]]},{\"domain\":\"fire_rescue\",\"role\":\"employed\",\"eligibility\":\"authorised_fire_rescue_task_available\",\"handler\":\"saltwater_fire_rescue_outcome\",\"actions\":[[\"Receive a fire-service mobilisation\",\"incident\"],[\"Assess fireground hazards\",\"incident scene\"],[\"Establish an exclusion zone\",\"hazard area\"],[\"Coordinate a building evacuation\",\"building\"],[\"Conduct a search-and-rescue sweep\",\"assigned area\"],[\"Request additional rescue resources\",\"incident\"],[\"Record a fire safety inspection\",\"premises\"],[\"Report a hazardous-material concern\",\"substance incident\"],[\"Complete equipment readiness checks\",\"response vehicle\"],[\"Submit a fire incident report\",\"incident record\"]]},{\"domain\":\"healthcare\",\"role\":\"employed\",\"eligibility\":\"authorised_healthcare_task_available\",\"handler\":\"saltwater_healthcare_outcome\",\"actions\":[[\"Register an arriving patient\",\"patient arrival\"],[\"Conduct an initial triage\",\"patient\"],[\"Record a clinical observation\",\"patient record\"],[\"Arrange a referral\",\"patient\"],[\"Coordinate an emergency transfer\",\"patient\"],[\"Check a medicine stock level\",\"medicine\"],[\"Record a safeguarding concern\",\"patient welfare\"],[\"Schedule a follow-up appointment\",\"patient\"],[\"Prepare a discharge plan\",\"patient\"],[\"Report a clinical safety incident\",\"care incident\"]]},{\"domain\":\"housing_property\",\"role\":\"employed\",\"eligibility\":\"authorised_housing_property_task_available\",\"handler\":\"saltwater_housing_property_outcome\",\"actions\":[[\"Register a property maintenance request\",\"property\"],[\"Inspect a reported building defect\",\"building\"],[\"Verify a premises access point\",\"access point\"],[\"Record a vacant unit inspection\",\"unit\"],[\"Arrange an authorised repair visit\",\"property\"],[\"Update a building occupancy record\",\"building\"],[\"Report an unsafe structure\",\"premises\"],[\"Reconcile a property address\",\"property record\"],[\"Schedule a fire-safety inspection\",\"building\"],[\"Close a completed maintenance case\",\"work order\"]]},{\"domain\":\"education\",\"role\":\"teacher\",\"eligibility\":\"authorised_education_task_available\",\"handler\":\"saltwater_education_outcome\",\"actions\":[[\"Record student attendance\",\"class register\"],[\"Contact a parent about absence\",\"student absence\"],[\"Prepare a lesson plan\",\"class\"],[\"Record a safeguarding referral\",\"student concern\"],[\"Arrange learning support\",\"student\"],[\"Assess submitted coursework\",\"assignment\"],[\"Schedule a parent meeting\",\"student\"],[\"Record an examination accommodation\",\"student\"],[\"Report a campus safety issue\",\"school site\"],[\"Prepare an end-of-term report\",\"class\"]]},{\"domain\":\"civic_government\",\"role\":\"employed\",\"eligibility\":\"authorised_civic_government_task_available\",\"handler\":\"saltwater_civic_government_outcome\",\"actions\":[[\"Register a public-service request\",\"service request\"],[\"Verify an applicant submission\",\"application\"],[\"Schedule a civic appointment\",\"applicant\"],[\"Process an approved permit\",\"permit\"],[\"Refer a complex case\",\"case file\"],[\"Record a public consultation response\",\"consultation\"],[\"Update an official register\",\"register entry\"],[\"Notify an applicant of a decision\",\"application\"],[\"Reconcile a service backlog\",\"work queue\"],[\"Publish an approved public notice\",\"notice\"]]},{\"domain\":\"media_information\",\"role\":\"employed\",\"eligibility\":\"authorised_media_information_task_available\",\"handler\":\"saltwater_media_information_outcome\",\"actions\":[[\"Verify a public-interest tip\",\"news tip\"],[\"Request an official comment\",\"public authority\"],[\"Check a source document\",\"document\"],[\"Prepare a factual incident brief\",\"verified incident\"],[\"Correct a published factual error\",\"published report\"],[\"Record a source-protection decision\",\"source record\"],[\"Attend a public briefing\",\"briefing\"],[\"Submit a public information request\",\"information request\"],[\"Verify a correction notice\",\"correction\"],[\"Publish an approved community notice\",\"public notice\"]]},{\"domain\":\"sanitation_environment\",\"role\":\"employed\",\"eligibility\":\"authorised_sanitation_environment_task_available\",\"handler\":\"saltwater_sanitation_environment_outcome\",\"actions\":[[\"Log a missed waste collection\",\"collection route\"],[\"Inspect an illegal dumping report\",\"site\"],[\"Schedule a waste collection\",\"premises\"],[\"Record a recycling contamination issue\",\"recycling load\"],[\"Inspect a drainage obstruction\",\"drainage asset\"],[\"Report a pollution observation\",\"environmental site\"],[\"Arrange a street-cleaning task\",\"street segment\"],[\"Record a pest-control request\",\"property\"],[\"Verify a cleared dumping site\",\"site\"],[\"Escalate an environmental hazard\",\"environmental incident\"]]},{\"domain\":\"transport_hub\",\"role\":\"employed\",\"eligibility\":\"authorised_transport_hub_task_available\",\"handler\":\"saltwater_transport_hub_outcome\",\"actions\":[[\"Record a passenger-service disruption\",\"service\"],[\"Inspect a terminal safety concern\",\"terminal\"],[\"Coordinate a passenger assistance request\",\"passenger\"],[\"Update a departure information board\",\"service\"],[\"Manage a lost-property report\",\"lost item\"],[\"Record an accessible travel request\",\"journey\"],[\"Coordinate a service replacement\",\"route\"],[\"Report a platform obstruction\",\"platform\"],[\"Verify a vehicle service defect\",\"vehicle\"],[\"Close a passenger complaint\",\"complaint\"]]},{\"domain\":\"emergency_management\",\"role\":\"employed\",\"eligibility\":\"authorised_emergency_management_task_available\",\"handler\":\"saltwater_emergency_management_outcome\",\"actions\":[[\"Log an emergency warning\",\"hazard alert\"],[\"Assess a district impact report\",\"district\"],[\"Open an emergency coordination record\",\"incident\"],[\"Request a resource status update\",\"response agency\"],[\"Coordinate an evacuation reception point\",\"reception site\"],[\"Record a shelter capacity update\",\"shelter\"],[\"Issue an approved public safety message\",\"alert\"],[\"Track a critical supply request\",\"supply request\"],[\"Record an interagency decision\",\"coordination meeting\"],[\"Complete an incident recovery review\",\"emergency incident\"]]}],\"contexts\":[\"at the start of the duty period\",\"during routine operations\",\"after a new instruction\",\"when a deadline is approaching\",\"following a reported discrepancy\",\"when a service is disrupted\",\"after a supervisor review\",\"during a busy operating period\",\"before a formal handover\",\"after the task is completed\"]}")
CONTEXTS = tuple(_SOURCE["contexts"])
_DOMAIN_ROWS = tuple(_SOURCE["domains"])

def _build_actions() -> tuple[NPCActionExtensionDefinition, ...]:
    actions = []
    for domain_index, row in enumerate(_DOMAIN_ROWS):
        if len(row["actions"]) != 10:
            raise ValueError(f"domain {row['domain']} must define ten base actions")
        for action_index, (base_action, operational_object) in enumerate(row["actions"]):
            for context_index, context in enumerate(CONTEXTS):
                sequence = domain_index * 100 + action_index * 10 + context_index + 2001
                # Only actions with an existing canonical domain owner are active.
                # Other catalogue rows cannot report generic activity as domain completion.
                implemented = (
                    (row["domain"] == "police_patrol"
                     and base_action in POLICE_PATROL_ACTIVITY_TYPES)
                    or
                    (row["domain"] == "police_response"
                     and base_action in POLICE_RESPONSE_TRANSITIONS)
                )
                actions.append(NPCActionExtensionDefinition(
                    action_id=f"NPC-ACT-{sequence:04d}",
                    domain=row["domain"],
                    name=f"{base_action} — {context}",
                    eligible_roles=(row["role"],),
                    operational_object=operational_object,
                    prerequisites=(row["eligibility"], f"action:{row['domain']}:{base_action}"),
                    outcome_handler=row["handler"],
                    base_action=base_action,
                    context=context,
                    runtime_status=("implemented" if implemented else "not_implemented"),
                ))
    return tuple(actions)

NPC_ACTION_EXTENSIONS = _build_actions()
NPC_ACTION_EXTENSION_BY_ID = {item.action_id: item for item in NPC_ACTION_EXTENSIONS}

def extension_actions_for_role(role: str) -> tuple[NPCActionExtensionDefinition, ...]:
    if not isinstance(role, str) or not role:
        return ()
    return tuple(item for item in NPC_ACTION_EXTENSIONS if role in item.eligible_roles)

def validate_extension_catalogue(actions: Iterable[NPCActionExtensionDefinition] = NPC_ACTION_EXTENSIONS) -> None:
    items = tuple(actions)
    ids = tuple(item.action_id for item in items)
    if len(items) != 2000 or len(set(ids)) != 2000:
        raise ValueError("NPC action extension catalogue must contain 2,000 unique actions")
    if ids[0] != "NPC-ACT-2001" or ids[-1] != "NPC-ACT-4000":
        raise ValueError("NPC action extension IDs must span NPC-ACT-2001 through NPC-ACT-4000")
    if len(_DOMAIN_ROWS) != 20 or len(CONTEXTS) != 10:
        raise ValueError("NPC action extension catalogue domain/context dimensions are invalid")
    for index, item in enumerate(items):
        if (item.action_id != f"NPC-ACT-{index + 2001:04d}" or item.duration_ticks != 1
                or len(item.prerequisites) != 2):
            raise ValueError("NPC action extension sequence or hand-off delay is invalid")
    for row in _DOMAIN_ROWS:
        domain_actions = tuple(item for item in items if item.domain == row["domain"])
        if len(domain_actions) != 100 or len({item.base_action for item in domain_actions}) != 10:
            raise ValueError(f"domain {row['domain']} must contain 100 actions and ten base operations")
    if (sum(item.runtime_status == "implemented" for item in items) != 120
            or sum(item.runtime_status == "not_implemented" for item in items) != 1880):
        raise ValueError("only the 100 BP10 patrol and 20 BP11 dispatch context variants with canonical owners may be active")

validate_extension_catalogue()
