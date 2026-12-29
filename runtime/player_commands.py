"""Canonical Saltwater player command catalogue and typed parser.

This is the sole grammar/metadata authority used by the interface, gateway,
trusted host and ChatGPT tool boundary. Parsing is pure and never dispatches.
"""
from __future__ import annotations

import shlex
import json
import re
from dataclasses import dataclass
from enum import Enum
from types import MappingProxyType
from typing import Final

from runtime.bp01_foundations import is_exact_hidden_truth_reveal_trigger


class CommandClass(str, Enum):
    READ_ONLY = "read_only"
    PRESENTATION_STATE = "presentation_state"
    DOMAIN_MUTATION = "domain_runtime_mutation"


class ParseErrorCode(str, Enum):
    EMPTY_INPUT = "empty_input"
    MALFORMED_SYNTAX = "malformed_syntax"
    UNKNOWN_COMMAND = "unknown_command"
    MISSING_ARGUMENT = "missing_argument"
    INVALID_ARGUMENT_COUNT = "invalid_argument_count"
    INVALID_VALUE = "invalid_value"


@dataclass(frozen=True, slots=True)
class PlayerCommandDefinition:
    command_id: str
    token: str
    purpose: str
    owner: str
    argument_grammar: str
    classification: CommandClass
    permission_action: str
    confirmation_required: bool = False
    may_advance_time: bool = False


@dataclass(frozen=True, slots=True)
class ParsedPlayerCommand:
    definition: PlayerCommandDefinition
    arguments: tuple[str, ...]
    original_text: str

    @property
    def token(self) -> str:
        return self.definition.token

    @property
    def permission_action(self) -> str:
        return self.definition.permission_action


@dataclass(frozen=True, slots=True)
class CommandParseError:
    code: ParseErrorCode
    message: str
    supplied_token: str | None = None


@dataclass(frozen=True, slots=True)
class CommandParseResult:
    """Immutable typed result; exactly one of command/error is populated."""
    command: ParsedPlayerCommand | None = None
    error: CommandParseError | None = None

    def __post_init__(self) -> None:
        if (self.command is None) == (self.error is None):
            raise ValueError("exactly one of command or error is required")

    @property
    def ok(self) -> bool:
        return self.command is not None


def _definition(
    token: str,
    purpose: str,
    owner: str,
    classification: CommandClass,
    grammar: str = "no arguments",
    *,
    permission_action: str | None = None,
    may_advance_time: bool = False,
) -> PlayerCommandDefinition:
    return PlayerCommandDefinition(
        command_id=f"player.{token}.v1",
        token=token,
        purpose=purpose,
        owner=owner,
        argument_grammar=grammar,
        classification=classification,
        permission_action=permission_action or f"player.command.{token}",
        may_advance_time=may_advance_time,
    )


_DEFINITIONS: Final[tuple[PlayerCommandDefinition, ...]] = (
    _definition("help", "Show available commands", "BP-40 Interface", CommandClass.READ_ONLY),
    _definition("bingo", "Reveal hidden case truth on exact player request", "BP-01 Foundations", CommandClass.READ_ONLY, permission_action="reveal_hidden_truth"),
    _definition("status", "Show runtime and simulation clock", "BP-40 Interface", CommandClass.READ_ONLY),
    _definition("profile", "Show the active player profile", "BP-40 Interface", CommandClass.READ_ONLY),
    _definition("recruit", "Request entry as a recruit", "BP-04 Recruitment", CommandClass.DOMAIN_MUTATION),
    _definition("career", "Inspect recruit intake and career status", "BP-04 Personnel", CommandClass.READ_ONLY),
    _definition("start", "Enter active play", "BP-40 Runtime Lifecycle", CommandClass.DOMAIN_MUTATION),
    _definition("pause", "Pause the simulation", "BP-40 Runtime Lifecycle", CommandClass.DOMAIN_MUTATION),
    _definition("resume", "Resume active play", "BP-40 Runtime Lifecycle", CommandClass.DOMAIN_MUTATION),
    _definition("quit", "Leave the game; world time stops", "BP-40 Runtime Lifecycle", CommandClass.DOMAIN_MUTATION),
    _definition("home", "Show the player home / shift desk", "BP-40 Interface", CommandClass.PRESENTATION_STATE),
    _definition("workspaces", "List all workspaces", "BP-40 Interface", CommandClass.READ_ONLY),
    _definition("workspace", "Select an exact workspace ID", "BP-40 Interface", CommandClass.PRESENTATION_STATE, "one exact workspace ID"),
    _definition("back", "Return to the previous workspace", "BP-40 Interface", CommandClass.PRESENTATION_STATE),
    _definition("where", "Show current workspace and selected-record state", "BP-40 Interface", CommandClass.READ_ONLY),
    _definition("find", "Search public property, address or business records", "BP-04 Property Lookup", CommandClass.READ_ONLY, "address|property|business plus search text"),
    _definition("inspect", "Inspect one property, address, building, premises, unit, access point, business or establishment", "BP-04 Property Lookup", CommandClass.READ_ONLY, "one entity type and one stable ID"),
    _definition("navigate", "Preview a route on the accepted BP02 road graph without moving the player", "BP-02 City Geography", CommandClass.READ_ONLY, "road <atlas-road-name> for junction choices, or car|walk plus exact origin and destination node/access-point IDs", permission_action="player.command.find"),
    _definition("travel", "Move the player along accepted BP02 road segments using the shared BP37 clock", "BP-02 / BP-35 / BP-37", CommandClass.DOMAIN_MUTATION, "start car|walk <origin-id> <destination-id> <journey-uuid> | continue|stop <journey-uuid> | status", permission_action="player.command.travel", may_advance_time=True),
    _definition("dispatch", "View the dispatch board, assign a ready unit, or progress a deployment", "BP-11 Dispatch", CommandClass.DOMAIN_MUTATION, "assign <incident-id> or a deployment lifecycle action plus deployment ID"),
    _definition("investigation", "Open and manage player-directed investigative work", "BP-16 Investigation", CommandClass.DOMAIN_MUTATION, "list|create|show|report|lead|task|request|dispatch|progress"),
    _definition("interview", "Create and manage text-first interview records", "BP-19 Interviews", CommandClass.DOMAIN_MUTATION, "list|create|show|start|pause|resume|turn|npc-turn|role|notice|derivative|translation|dispute|complete"),
    _definition("surveillance", "Record fictional surveillance operations and observations", "BP-20 Surveillance", CommandClass.DOMAIN_MUTATION, "list|create|show|authorize|start|pause|resume|complete|cancel|source|source-status|observe|link|summary|coverage"),
    _definition("intelligence", "Record and review fictional intelligence reports", "BP-21 Intelligence", CommandClass.DOMAIN_MUTATION, "list|receive|show|evaluate|link|supersede|withdraw|product|disseminate"),
    _definition("scene", "Manage fictional crime-scene records, boundaries, hazards, searches and handovers", "BP-22 Crime Scenes", CommandClass.DOMAIN_MUTATION, "list|create|show|state|access|area|area-status|boundary|boundary-status|hazard|hazard-status|search|handover|note|recovery|recovery-detail"),
    _definition("evidence", "Manage fictional exhibits, custody, integrity, disclosure and retention", "BP-23 Evidence Management", CommandClass.DOMAIN_MUTATION, "list|register|show|custody|transfer|accept|reject|condition|package|forensic-submit|forensic-return|quarantine|recovery|digital|access|disclose|court|retention|dispose|exception|resolve-exception|correct"),
    _definition("forensics", "Manage fictional forensic examinations, samples, quality review and reports", "BP-24 Forensic Examination", CommandClass.DOMAIN_MUTATION, "list|request|show|status|finding|sample|qa|report|addendum|correct"),
    _definition("arrest", "Manage fictional arrests, warrants, searches and seizure links", "BP-25 Arrests and Warrants", CommandClass.DOMAIN_MUTATION, "list|consider|show|decide|execute|safeguards|execution-detail|property|warrant|warrant-submit|warrant-serve|warrant-execute|search"),
    _definition("custody", "Manage fictional custody handover, detention and release", "BP-26 Custody and Detention", CommandClass.DOMAIN_MUTATION, "list|intake|show|check|contact|release|transfer|resolve"),
    _definition("legal", "Manage fictional legal referrals, charge decisions and court filing", "BP-27 Legal Processes", CommandClass.DOMAIN_MUTATION, "list|create|show|submit|decide|disclose|file"),
    _definition("court", "Manage fictional court hearings, material, verdicts and orders", "BP-28 Courts and Outcomes", CommandClass.DOMAIN_MUTATION, "list|receive|show|hearing|hear|material|verdict|order"),
    _definition("corrections", "Execute fictional court sentences and correctional orders", "BP-29 Corrections", CommandClass.DOMAIN_MUTATION, "list|receive|show|admit|supervise|complete|release"),
    _definition("governance", "Record and review fictional department governance decisions", "BP-30 Department Governance", CommandClass.DOMAIN_MUTATION, "list|record|show|status"),
    _definition("standards", "Manage fictional professional-standards complaints and findings", "BP-31 Professional Standards", CommandClass.DOMAIN_MUTATION, "list|create|show|allegation|source|status|finding|outcome"),
    _definition("academy", "Explore and participate in the Saltwater Police Academy", "BP-32 Police Academy", CommandClass.DOMAIN_MUTATION, "schools|courses|cadres|mandatory|practicals|recruit progression|simulator exercises"),
    _definition("training", "Manage fictional police courses, attendance, assessment and qualifications", "BP-32 Training and Development", CommandClass.DOMAIN_MUTATION, "list|course|enrol|show|attendance|complete|assess|award"),
    _definition("hr", "Browse civilian occupations and manage employment leave and attendance", "BP-33 Human Resources", CommandClass.DOMAIN_MUTATION, "occupations [sector-code]|occupation <occupation-id>|list|leave|leave-show|cancel-leave|attendance|attendance-show|payroll-check"),
    _definition("finance", "Manage fictional budgets, commitments and balanced journals", "BP-34 Finance and Procurement", CommandClass.DOMAIN_MUTATION, "list|budget|budget-show|commit|commit-show|close|journal|journal-show"),
    _definition("resources", "Read BP09 unit resource readiness and inventory", "BP-09 Police Resources", CommandClass.READ_ONLY, "readiness <unit-id> | inventory <unit-id>", permission_action="bp09.resources.command"),
    _definition("chief", "View renewal offers and manage Chief succession", "BP-05 Command", CommandClass.DOMAIN_MUTATION, "[status|accept|reject|selection|interview <personnel-id> <six scores>|appoint]"),
    _definition("mail", "Use the BP41 internal departmental mailbox", "BP-41 Notifications and Reporting", CommandClass.DOMAIN_MUTATION, "directory [search]|inbox|sent|drafts|read <message-uuid>|archive <message-uuid>|draft <person-ref> <quoted-subject> <quoted-message>|send-draft <message-uuid>|send <person-ref> <quoted-subject> <quoted-message>"),
    _definition("case", "Inspect cases and assign case ownership", "BP-15 Case Management", CommandClass.DOMAIN_MUTATION, "show <case-id>|assign <case-id> <expected-owner-ref|-> <new-owner-ref> \"reason\" <source-ref> <idempotency-key>"),
)

COMMAND_CATALOGUE: Final[tuple[PlayerCommandDefinition, ...]] = _DEFINITIONS
COMMAND_BY_TOKEN: Final = MappingProxyType({
    item.token: item for item in COMMAND_CATALOGUE
})
if len(COMMAND_BY_TOKEN) != len(COMMAND_CATALOGUE):
    raise RuntimeError("duplicate player command token in canonical catalogue")
COMMAND_IDS: Final[frozenset[str]] = frozenset(item.command_id for item in COMMAND_CATALOGUE)


def render_command_help() -> str:
    """Render the human help text from the canonical command definitions."""
    lines = ["Saltwater commands"]
    for item in COMMAND_CATALOGUE:
        if item.token == "bingo":
            continue  # Deliberately undisclosed in ordinary help and prompts.
        suffix = (" <id>" if item.token == "workspace" else
                  " <type> <query>" if item.token == "find" else
                  " <type> <id>" if item.token == "inspect" else
                  " road \"<atlas-road-name>\" | <car|walk> <origin-node-or-access-point-id> <destination-node-or-access-point-id>" if item.token == "navigate" else
                  " [start car|walk <origin> <destination> <journey-uuid>|continue <journey-uuid>|stop <journey-uuid>|status]" if item.token == "travel" else
                  " [assign <incident-id>]" if item.token == "dispatch" else
                  " [list|create|show|lead|task|request|dispatch]" if item.token == "investigation" else
                  " [list|create|show|start|pause|resume|turn|npc-turn|role|notice|derivative|translation|dispute|complete]" if item.token == "interview" else
                  " [list|create|show|authorize|start|pause|resume|complete|cancel|source|source-status|observe|link|summary|coverage]" if item.token == "surveillance" else
                  " [list|receive|show|evaluate|link|supersede|withdraw|product|disseminate]" if item.token == "intelligence" else
                  " [list|create|show|state|access|area|area-status|boundary|boundary-status|hazard|hazard-status|search|handover|note|recovery|recovery-detail]" if item.token == "scene" else
                  " [list|register|show|custody|transfer|accept|reject|condition|package|forensic-submit|forensic-return|quarantine|recovery|digital|access|disclose|court|retention|dispose|exception|resolve-exception|correct]" if item.token == "evidence" else
                  " [list|request|show|status|finding|report|addendum]" if item.token == "forensics" else
                  " [status|accept|reject|selection|interview <personnel-id> <six scores>|appoint]" if item.token == "chief" else
                  " [directory [search]|inbox|sent|drafts|read <message-uuid>|archive <message-uuid>|draft <person-ref> \"subject\" \"message\"|send-draft <message-uuid>|send <person-ref> \"subject\" \"message\"]" if item.token == "mail" else
                  " [show <case-id>|assign <case-id> <expected-owner-ref|-> <new-owner-ref> \"reason\" <source-ref> <idempotency-key>]" if item.token == "case" else
                  " [readiness|inventory <unit-id>]" if item.token == "resources" else
                  " [list|create|show|submit|decide|disclose|file]" if item.token == "legal" else
                  " [schools|school|curriculum|courses|course|eligibility|enrol|qualification-action|handoff-show|remedial|appeal|appeal-decision|cadres|staff [post-or-npc-ref]|timetable|pathway|npc-cycle|mandatory|practicals|exercise|calendar|obligations|obligation-book|obligation-result|credit|transcript|notifications|honours-refer|honours-assess|honours-issue|recruit-start|recruit-show|recruit-month|recruit-practical|recruit-graduate]" if item.token == "academy" else
                  " [list|receive|show|hearing|hear|material|verdict|order]" if item.token == "court" else "")
        lines.append(f"  {item.token}{suffix}  {item.purpose}")
    return "\n".join(lines)


def parse_player_command(
    text: str,
    *,
    require_canonical_token: bool = False,
    require_canonical_spacing: bool = False,
) -> CommandParseResult:
    """Parse one command without fuzzy matching, rewriting or target guessing."""
    if not isinstance(text, str) or not text.strip():
        return CommandParseResult(error=CommandParseError(
            ParseErrorCode.EMPTY_INPUT, "Enter a command. Type help for the list."
        ))
    try:
        parts = shlex.split(text, posix=True)
    except ValueError:
        return CommandParseResult(error=CommandParseError(
            ParseErrorCode.MALFORMED_SYNTAX, "Malformed command syntax."
        ))
    if not parts:
        return CommandParseResult(error=CommandParseError(
            ParseErrorCode.EMPTY_INPUT, "Enter a command. Type help for the list."
        ))

    supplied = parts[0]
    token = supplied if require_canonical_token else supplied.casefold()
    definition = COMMAND_BY_TOKEN.get(token)
    if definition is None:
        return CommandParseResult(error=CommandParseError(
            ParseErrorCode.UNKNOWN_COMMAND, f"Unknown command: {supplied}. Type help.",
            supplied_token=supplied,
        ))
    if token == "bingo" and not is_exact_hidden_truth_reveal_trigger(text):
        return CommandParseResult(error=CommandParseError(
            ParseErrorCode.UNKNOWN_COMMAND,
            "Unknown command. Type help.", supplied_token=supplied,
        ))
    if require_canonical_spacing:
        canonical = text == text.strip() and text == " ".join(parts)
        if not canonical or supplied != definition.token:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.MALFORMED_SYNTAX, "Command must use its exact canonical form.",
                supplied_token=supplied,
            ))

    args = tuple(parts[1:])
    if definition.token == "workspace":
        if not args:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.MISSING_ARGUMENT, "Use workspace <exact-id>. Type workspaces.",
                supplied_token=supplied,
            ))
        if len(args) != 1:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, "workspace accepts exactly one workspace ID.",
                supplied_token=supplied,
            ))
        from runtime.player_workspace import WORKSPACE_BY_ID
        if args[0] not in WORKSPACE_BY_ID:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, f"Unknown workspace ID: {args[0]}",
                supplied_token=supplied,
            ))
    elif definition.token == "resources":
        if len(args) != 2:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                "Use resources readiness|inventory <unit-id>.",
                supplied_token=supplied,
            ))
        if args[0] not in {"readiness", "inventory"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Resources supports readiness or inventory.",
                supplied_token=supplied,
            ))
        if re.fullmatch(r"[A-Z0-9][A-Z0-9_-]{0,119}", args[1]) is None:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Enter an exact canonical unit ID.",
                supplied_token=supplied,
            ))
    elif definition.token == "find":
        if not args:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.MISSING_ARGUMENT,
                "Use find address|property|business <search text>.",
                supplied_token=supplied,
            ))
        if args[0] not in {"address", "property", "business"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "find supports address, property or business.",
                supplied_token=supplied,
            ))
        if len(args) < 2:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.MISSING_ARGUMENT,
                "Use find <type> <search text>.",
                supplied_token=supplied,
            ))
        if len(" ".join(args[1:]).strip()) < 2:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Search text must contain at least two characters.",
                supplied_token=supplied,
            ))
    elif definition.token == "inspect":
        if len(args) != 2:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                "Use inspect <entity-type> <stable-id>.",
                supplied_token=supplied,
            ))
        if args[0] not in {
            "property", "address", "building", "premises", "unit",
            "access_point", "business", "establishment",
        }:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported BP04 entity type.",
                supplied_token=supplied,
            ))
    elif definition.token == "navigate":
        if len(args) == 2 and args[0] == "road":
            if not args[1].strip() or len(args[1]) > 120:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Enter an atlas road name (maximum 120 characters).",
                    supplied_token=supplied,
                ))
        elif len(args) == 3:
            if args[0] not in {"car", "walk"}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Route preview supports car or walk.", supplied_token=supplied,
                ))
            if any(not value.strip() or len(value) > 160 for value in args[1:]):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Enter exact canonical BP02 endpoint IDs (maximum 160 characters).",
                    supplied_token=supplied,
                ))
        else:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                'Use navigate road "exact atlas road name" or navigate car|walk <origin-id> <destination-id>.',
                supplied_token=supplied,
            ))
    elif definition.token == "travel":
        action = args[0] if args else ""
        if action == "status" and len(args) == 1:
            pass
        elif action == "start" and len(args) == 5:
            if args[1] not in {"car", "walk"}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Travel supports car or walk.", supplied_token=supplied,
                ))
            if any(not value.strip() or len(value) > 160 for value in args[2:4]):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Enter exact BP02 origin and destination IDs.",
                    supplied_token=supplied,
                ))
            from uuid import UUID
            try:
                UUID(args[4])
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Journey reference must be a UUID.", supplied_token=supplied,
                ))
        elif action in {"continue", "stop"} and len(args) == 2:
            from uuid import UUID
            try:
                UUID(args[1])
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Journey reference must be a UUID.", supplied_token=supplied,
                ))
        else:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                "Use travel start car|walk <origin-id> <destination-id> <journey-uuid>, travel continue|stop <journey-uuid>, or travel status.",
                supplied_token=supplied,
            ))
    elif definition.token == "surveillance":
        action = args[0] if args else ""
        expected = {
            "list": (1, "surveillance list"),
            "create": (7, 'surveillance create <operation-id> <case-id> <investigation-id> <authority-ref> <scope> "<purpose>"'),
            "show": (2, "surveillance show <operation-id>"),
            "authorize": (2, "surveillance authorize <operation-id>"),
            "start": (2, "surveillance start <operation-id>"),
            "pause": (2, "surveillance pause <operation-id>"),
            "resume": (2, "surveillance resume <operation-id>"),
            "complete": (2, "surveillance complete <operation-id>"),
            "cancel": (2, "surveillance cancel <operation-id>"),
            "source": (7, 'surveillance source <operation-id> <source-id> <PHYSICAL|FIXED_SOURCE|MOBILE_SOURCE> <location-ref> "<description>" "<limitations>"'),
            "source-status": (4, "surveillance source-status <operation-id> <source-id> <AVAILABLE|DEGRADED|UNAVAILABLE|RETIRED>"),
            "observe": (7, 'surveillance observe <operation-id> <observation-id> <source-id> <certainty> "<description>" "<limitation>"'),
            "link": (3, "surveillance link <operation-id> <external-source-ref>"),
            "summary": (5, 'surveillance summary <operation-id> <summary-id> <observation-id[,observation-id]> "<summary text>"'),
            "coverage": (2, "surveillance coverage <operation-id>"),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use surveillance list|create|show|authorize|start|pause|resume|complete|cancel|source|source-status|observe|link|summary|coverage.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) not in (count if isinstance(count, set) else {count}):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if action == "source-status" and args[3] not in {"AVAILABLE", "DEGRADED", "UNAVAILABLE", "RETIRED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown source status.", supplied_token=supplied,
            ))
        if action == "source" and args[3] not in {"PHYSICAL", "FIXED_SOURCE", "MOBILE_SOURCE"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Source type must be PHYSICAL, FIXED_SOURCE or MOBILE_SOURCE.",
                supplied_token=supplied,
            ))
    elif definition.token == "chief":
        action = args[0] if args else "status"
        if action in {"status", "accept", "reject", "selection", "appoint"}:
            if len(args) > 1:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_ARGUMENT_COUNT,
                    f"chief {action} accepts no additional arguments.",
                    supplied_token=supplied,
                ))
        elif action == "interview":
            if len(args) != 8:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_ARGUMENT_COUNT,
                    "Use chief interview <personnel-id> <six whole-number scores from 0 to 100>.",
                    supplied_token=supplied,
                ))
            from uuid import UUID
            try:
                UUID(args[1])
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Interview personnel ID must be a UUID.",
                    supplied_token=supplied,
                ))
            try:
                scores = [int(value) for value in args[2:]]
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "All six interview scores must be whole numbers from 0 to 100.",
                    supplied_token=supplied,
                ))
            if any(value < 0 or value > 100 for value in scores):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "All six interview scores must be from 0 to 100.",
                    supplied_token=supplied,
                ))
        else:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use chief [status|accept|reject|selection|interview <personnel-id> <six scores>|appoint].",
                supplied_token=supplied,
            ))
    elif definition.token == "investigation":
        action = args[0] if args else ""
        expected = {
            "list": (1, "investigation list"),
            "create": (4, 'investigation create <investigation-id> <case-id> "<title>"'),
            "show": (2, "investigation show <investigation-id>"),
            "report": (3, "investigation report <investigation-id> <report-id>"),
            "lead": (5, 'investigation lead <investigation-id> <lead-id> "<description>" "<basis>"'),
            "task": (4, 'investigation task <investigation-id> <task-id> "<description>"'),
            "request": (8, 'investigation request <id> <request-id> <BP17-BP27> <action> "<scope>" "<purpose>" <authority-ref>'),
            "dispatch": (4, 'investigation dispatch <id> <request-id> "<payload-json-object>"'),
            "progress": (7, 'investigation progress <id> <request-id> <workflow> <operation> <authority-ref> "<owner-fields-json-object>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use investigation list|create|show|report|lead|task|request|dispatch|progress. Type help for details.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if action in {"create", "show", "report", "lead", "task", "request", "dispatch", "progress"}:
            identifiers = args[1:2] if action == "show" else args[1:3]
            if any(not value.strip() for value in identifiers):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Investigation record IDs cannot be blank.",
                    supplied_token=supplied,
                ))
        if action == "request":
            if args[3] not in {f"BP{number}" for number in range(17, 28)}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Specialist owner must be BP17 through BP27.",
                    supplied_token=supplied,
                ))
            if any(not value.strip() for value in args[4:]):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Specialist request fields cannot be blank.",
                    supplied_token=supplied,
                ))
        if action == "dispatch":
            try:
                payload = json.loads(args[3])
            except (TypeError, ValueError):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Specialist dispatch payload must be valid JSON.",
                    supplied_token=supplied,
                ))
            if not isinstance(payload, dict):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Specialist dispatch payload must be a JSON object.",
                    supplied_token=supplied,
                ))
        if action == "progress":
            if any(not value.strip() for value in args[3:6]):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE,
                    "Owner workflow, operation and authority reference are required.",
                    supplied_token=supplied,
                ))
            try:
                payload = json.loads(args[6])
            except (TypeError, ValueError):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Owner progression fields must be valid JSON.",
                    supplied_token=supplied,
                ))
            if not isinstance(payload, dict):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Owner progression fields must be a JSON object.",
                    supplied_token=supplied,
                ))
    elif definition.token == "interview":
        action = args[0] if args else ""
        expected = {
            "list": (1, "interview list"),
            "create": (5, 'interview create <interview-id> <case-id> <participant-id> "<purpose>"'),
            "show": (2, "interview show <interview-id>"),
            "start": (2, "interview start <interview-id>"),
            "pause": (2, "interview pause <interview-id>"),
            "resume": (2, "interview resume <interview-id>"),
            "turn": (5, 'interview turn <interview-id> <speaker-id> <QUESTION|ANSWER|NON_ANSWER|VOLUNTEERED|CLARIFICATION|NOTE|BREAK|INTERRUPTION> "<exact text>"'),
            "npc-turn": (5, 'interview npc-turn <interview-id> <npc:person-id> <ANSWER|NON_ANSWER|VOLUNTEERED|CLARIFICATION> "<player question>"'),
            "role": (4, "interview role <interview-id> <participant-id> <INTERVIEWER|INTERVIEWEE|RECORDER|INTERPRETER|REPRESENTATIVE|SUPPORT|OBSERVER>"),
            "notice": (6, 'interview notice <interview-id> <recipient-id> <PREPARED|DELIVERED|ACKNOWLEDGED|DISPUTED> <authority-ref> "<notice text>"'),
            "derivative": (6, 'interview derivative <interview-id> <derivative-id> <TRANSCRIPT|SUMMARY|ADOPTED_STATEMENT> <source-turn-id[,source-turn-id]> "<content>"'),
            "translation": (7, 'interview translation <interview-id> <derivative-id> <source-turn-id[,source-turn-id]> <source-language> <target-language> "<translated text>"'),
            "dispute": (6, 'interview dispute <interview-id> <dispute-id> <target-id> <OPEN|RESOLVED|WITHDRAWN|REFUSED_TO_ADOPT> "<reason>"'),
            "complete": (2, "interview complete <interview-id>"),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use interview list|create|show|start|pause|resume|turn|npc-turn|role|notice|derivative|translation|dispute|complete.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if action == "access" and args[3] not in {"OPEN", "SAMPLE", "TEST", "VIEW", "RETURN"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown exhibit access action.",
                supplied_token=supplied,
            ))
        if action == "exception" and args[3] not in {"MISLABEL", "CONTAMINATION", "LOSS", "DAMAGE", "TAMPERING", "DUPLICATE", "DISPUTED_OWNERSHIP", "OTHER"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown evidence exception kind.",
                supplied_token=supplied,
            ))
        if action == "correct" and args[3] not in {"description", "category"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Only description or category may be corrected.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Interview command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "npc-turn" and args[3] not in {
            "ANSWER", "NON_ANSWER", "VOLUNTEERED", "CLARIFICATION",
        }:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported NPC interview turn kind.",
                supplied_token=supplied,
            ))
        if action == "turn" and args[3] not in {
            "QUESTION", "ANSWER", "NON_ANSWER", "VOLUNTEERED",
            "CLARIFICATION", "NOTE", "BREAK", "INTERRUPTION",
        }:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported interview turn kind.",
                supplied_token=supplied,
            ))
        if action == "role" and args[3] not in {
            "INTERVIEWEE", "INTERVIEWER", "RECORDER", "INTERPRETER",
            "REPRESENTATIVE", "SUPPORT", "OBSERVER",
        }:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported interview participant role.",
                supplied_token=supplied,
            ))
        if action == "notice" and args[3] not in {
            "PREPARED", "DELIVERED", "ACKNOWLEDGED", "DISPUTED",
        }:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported interview notice status.",
                supplied_token=supplied,
            ))
        if action == "derivative" and args[3] not in {
            "TRANSCRIPT", "SUMMARY", "ADOPTED_STATEMENT",
        }:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Use TRANSCRIPT, SUMMARY or ADOPTED_STATEMENT; use translation for translations.",
                supplied_token=supplied,
            ))
        if action == "dispute" and args[4] not in {
            "OPEN", "RESOLVED", "WITHDRAWN", "REFUSED_TO_ADOPT",
        }:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported interview dispute status.",
                supplied_token=supplied,
            ))
        source_index = 4 if action == "derivative" else 3 if action == "translation" else None
        if source_index is not None and any(not item.strip() for item in args[source_index].split(",")):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Source turn IDs must be comma-separated non-empty IDs.",
                supplied_token=supplied,
            ))
        if action == "translation" and (not args[4].strip() or not args[5].strip()):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Translation source and target languages are required.",
                supplied_token=supplied,
            ))
    elif definition.token == "intelligence":
        action = args[0] if args else ""
        expected = {
            "list": (1, "intelligence list"),
            "receive": (8, 'intelligence receive <item-id> <source-ref> <source-type> <origin-ref|-> <handling> "<report text>" "<source limitations>"'),
            "show": (2, "intelligence show <item-id>"),
            "evaluate": (7, 'intelligence evaluate <item-id> <evaluation-id> <SOURCE_RELIABILITY|INFORMATION_CREDIBILITY> <grade> <framework> "<caveat>"'),
            "correct": (5, 'intelligence correct <item-id> "<corrected report text>" "<source limitations>" "<reason>"'),
            "link": (4, 'intelligence link <item-id> <record-ref> "<reason>"'),
            "supersede": (3, 'intelligence supersede <item-id> "<reason>"'),
            "withdraw": (3, 'intelligence withdraw <item-id> "<reason>"'),
            "product": (12, 'intelligence product <product-id> <title> <scope> <cutoff-tick> <item-id[,item-id]> <LOW|MODERATE|HIGH|UNKNOWN> "<explanation>" "<caveat>" "<gaps>" "<limitations>" "<contradictions>"'),
            "disseminate": (9, 'intelligence disseminate <product-id> <dissemination-id> <recipient-ref> "<purpose>" <authority-ref> "<scope>" "<restrictions>" <delivery-result>'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use intelligence list|receive|show|evaluate|correct|link|supersede|withdraw|product|disseminate.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) not in (count if isinstance(count, set) else {count}):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Intelligence command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "receive" and args[5] not in {"INTERNAL", "RESTRICTED", "COMPARTMENTED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown intelligence handling restriction.",
                supplied_token=supplied,
            ))
        if action == "evaluate" and args[3] not in {"SOURCE_RELIABILITY", "INFORMATION_CREDIBILITY"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Evaluate source reliability and information credibility separately.",
                supplied_token=supplied,
            ))
        if action == "product":
            if args[6] not in {"LOW", "MODERATE", "HIGH", "UNKNOWN"}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Unknown intelligence confidence grade.",
                    supplied_token=supplied,
                ))
            try:
                cutoff = int(args[4])
                if cutoff < 0:
                    raise ValueError
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Cutoff tick must be a non-negative whole number.",
                    supplied_token=supplied,
                ))
            if any(not ref.strip() for ref in args[5].split(",")):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Product item references must be comma-separated non-empty IDs.",
                    supplied_token=supplied,
                ))
    elif definition.token == "scene":
        action = args[0] if args else ""
        expected = {
            "list": (1, "scene list"),
            "create": (6, 'scene create <scene-id> <scene-type> <location-ref> <authority-ref> "<purpose>"'),
            "show": (2, "scene show <scene-id>"),
            "state": (4, 'scene state <scene-id> <SCENE_STATE> "<reason>"'),
            "access": (9, 'scene access <scene-id> <access-id> <person-ref> <role> <ENTER|EXIT|DISCOVERED_LATER> <purpose> <zone-ref> <uncertainty>'),
            "area": (5, 'scene area <scene-id> <area-id> "<description>" "<limitations>"'),
            "area-status": (6, 'scene area-status <scene-id> <area-id> <AREA_STATE> "<limitations>" "<reason>"'),
            "boundary": (7, 'scene boundary <scene-id> <boundary-id> "<description>" <access-point-ref|-> <CONFIDENCE> "<limitation>"'),
            "boundary-status": (7, 'scene boundary-status <scene-id> <boundary-id> <REVISED|RELEASED> <CONFIDENCE> "<limitation>" "<reason>"'),
            "hazard": (9, 'scene hazard <scene-id> <hazard-id> <category> "<description>" <SEVERITY> "<controls>" <escalation-source|-> "<limitations>"'),
            "hazard-status": (7, 'scene hazard-status <scene-id> <hazard-id> <CONTROLLED|ESCALATED|CLOSED> "<controls>" "<limitations>" "<reason>"'),
            "search": (8, 'scene search <scene-id> <activity-id> <area-id> "<method>" <person-ref> "<observations>" "<limitations>"'),
            "handover": (5, 'scene handover <scene-id> <npc-director-actor-ref> "<scope>" "<reason>"'),
            "note": (7, 'scene note <scene-id> <note-id> "<description>" <source-ref|-> <certainty> "<limitation>"'),
            "recovery": (4, 'scene recovery <scene-id> <BP23-recovery-ref> "<reason>"'),
            "recovery-detail": (7, 'scene recovery-detail <scene-id> <BP23-recovery-ref> <source-ref|-> <collector-ref|-> "<context>" "<limitations>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use scene list|create|show|state|access|area|area-status|boundary|boundary-status|hazard|hazard-status|search|handover|note|recovery|recovery-detail.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Scene command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "state" and args[2] not in {"PROPOSED", "DESIGNATED", "ASSESSED", "CONTROLLED", "EXAMINATION", "SUSPENDED", "RELEASED", "REOPENED", "CLOSED", "CANCELLED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown scene state.",
                supplied_token=supplied,
            ))
        if action == "access" and args[5] not in {"ENTER", "EXIT", "DISCOVERED_LATER"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown scene access action.",
                supplied_token=supplied,
            ))
        if action == "area-status" and args[3] not in {"PLANNED", "IN_PROGRESS", "COMPLETED", "PARTIAL", "INACCESSIBLE", "DEFERRED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown search-area state.",
                supplied_token=supplied,
            ))
        if action in {"boundary", "boundary-status"} and args[5 if action == "boundary" else 4] not in {"CONFIRMED", "ESTIMATED", "UNCERTAIN", "UNKNOWN"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown scene-boundary confidence.",
                supplied_token=supplied,
            ))
        if action == "boundary-status" and args[3] not in {"REVISED", "RELEASED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown scene-boundary status.",
                supplied_token=supplied,
            ))
        if action == "hazard" and args[5] not in {"LOW", "MODERATE", "HIGH", "CRITICAL", "UNKNOWN"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown scene-hazard severity.",
                supplied_token=supplied,
            ))
        if action == "hazard-status" and args[3] not in {"CONTROLLED", "ESCALATED", "CLOSED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown scene-hazard status.",
                supplied_token=supplied,
            ))
    elif definition.token == "evidence":
        action = args[0] if args else ""
        expected = {
            "list": (1, "evidence list"),
            "register": (7, 'evidence register <exhibit-id> <category> <source-ref> <scene-ref|-> <case-ref|-> "<description>"'),
            "show": (2, "evidence show <exhibit-id>"),
            "custody": (4, "evidence custody <exhibit-id> <custodian-ref> <location-ref>"),
            "corrections-transfer": (3, "custody corrections-transfer <custody-id> <bp29-execution-id>"),
            "corrections-transfer": (3, "custody corrections-transfer <custody-id> <bp29-execution-id>"),
            "transfer": (5, 'evidence transfer <exhibit-id> <transfer-id> <receiving-custodian-ref> "<purpose>"'),
            "accept": (5, 'evidence accept <exhibit-id> <transfer-id> <receiving-location-ref> "<reason>"'),
            "reject": (4, 'evidence reject <exhibit-id> <transfer-id> "<reason>"'),
            "condition": (6, 'evidence condition <exhibit-id> <condition-id> <assessor-ref> "<description>" "<limitation>"'),
            "package": (5, 'evidence package <exhibit-id> <package-ref> <seal-ref> "<purpose>"'),
            "forensic-submit": (6, 'evidence forensic-submit <exhibit-id> <submission-ref> <lab-ref> <authority-ref> "<purpose>"'),
            "forensic-return": (7, 'evidence forensic-return <exhibit-id> <lab-ref> <custodian-ref> <location-ref> <report-ref> "<reason>"'),
            "quarantine": (3, 'evidence quarantine <exhibit-id> "<reason>"'),
            "recovery": (8, 'evidence recovery <exhibit-id> <recovery-id> <location-ref> <method> <collector-ref> "<condition>" "<limitation>"'),
            "digital": (10, 'evidence digital <exhibit-id> <acquisition-id> <source-ref> <original-sha256> <acquired-sha256> <acquired-by> <format-ref> <byte-length> "<limitation>"'),
            "access": (9, 'evidence access <exhibit-id> <access-id> <OPEN|SAMPLE|TEST|VIEW|RETURN> <authority-ref> "<purpose>" "<condition-before>" "<condition-after>" "<limitation>"'),
            "disclose": (7, 'evidence disclose <exhibit-id> <disclosure-id> <recipient-ref> <authority-ref> <field[,field]> "<purpose>"'),
            "court": (7, 'evidence court <exhibit-id> <production-id> <court-ref> <authority-ref> <field[,field]> "<purpose>"'),
            "retention": (8, 'evidence retention <exhibit-id> <schedule-ref> <review-tick> <hold-ref[,hold-ref]|-> <authority-ref> <decision-ref> "<reason>"'),
            "dispose": (5, 'evidence dispose <exhibit-id> <authority-ref> <decision-ref> "<reason>"'),
            "exception": (7, 'evidence exception <exhibit-id> <exception-id> <MISLABEL|CONTAMINATION|LOSS|DAMAGE|DUPLICATE|DISPUTED_OWNERSHIP|OTHER> <source-ref> "<description>" "<limitation>"'),
            "resolve-exception": (5, 'evidence resolve-exception <exhibit-id> <exception-id> <resolution-ref> "<reason>"'),
            "correct": (7, 'evidence correct <exhibit-id> <correction-id> <description|category> "<new-value>" <source-ref> "<reason>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use evidence list|register|show|custody|transfer|accept|reject|condition|package|forensic-submit|forensic-return|quarantine|recovery|digital|access|disclose|court|retention|dispose|exception|resolve-exception|correct.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Evidence command values cannot be blank.",
                supplied_token=supplied,
            ))
    elif definition.token == "forensics":
        action = args[0] if args else ""
        expected = {
            "list": (1, "forensics list"),
            "request": (9, 'forensics request <examination-id> <case-ref> <exhibit-ref[,exhibit-ref]> "<purpose>" "<question>" <discipline> <method-ref> <authority-ref>'),
            "show": (2, "forensics show <examination-id>"),
            "status": (None, 'forensics status <examination-id> <ACCEPTED|IN_PROGRESS|PAUSED|COMPLETED|REVIEWED|REJECTED|CANCELLED> <examiner-ref|-> <method-ref|-> "<reason>" (ACCEPTED also requires method-version, equipment, reference-standard, competence, validation and limitations)'),
            "finding": (10, 'forensics finding <examination-id> <finding-id> <OBSERVATION|RESULT|INTERPRETATION|LIMITATION|EXCLUSION|INCONCLUSIVE> "<text>" "<limitation>" <raw-result|-> "<uncertainty>" <interpretation-scope> <source-ref[,source-ref]|->'),
            "sample": (16, 'forensics sample <examination-id> <sample-id> <exhibit-ref> <parent-sample|-> <SUBDIVIDE|TRANSFER|CONSUME|RETURN|NOT_REQUIRED> <quantity-before> <quantity-transferred> <quantity-consumed> <unit> <from-ref> <to-ref> <authority-ref> "<condition-before>" "<condition-after>" "<limitation>"'),
            "qa": (9, 'forensics qa <examination-id> <review-id> <independent-reviewer> <checklist-ref> <PASS|CONDITIONAL_PASS|FAIL> <validation-ref[,ref]> "<deviations>" "<corrective-action>"'),
            "report": (3, "forensics report <examination-id> <report-id>"),
            "addendum": (4, 'forensics addendum <examination-id> <report-id> "<text>"'),
            "correct": (7, 'forensics correct <examination-id> <report-id> <correction-id> "<corrected-text>" "<reason>" <source-ref>'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use forensics list|request|show|status|finding|sample|qa|report|addendum|correct.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        valid_count = (
            len(args) in {6, 12} if action == "status"
            else len(args) == count
        )
        if not valid_count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Forensic command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "status" and args[2] not in {"ACCEPTED", "IN_PROGRESS", "PAUSED", "COMPLETED", "REVIEWED", "REJECTED", "CANCELLED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown forensic examination status.",
                supplied_token=supplied,
            ))
        if action == "status" and args[2] == "ACCEPTED" and len(args) != 12:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if action == "finding" and args[3] not in {"OBSERVATION", "RESULT", "INTERPRETATION", "LIMITATION", "EXCLUSION", "INCONCLUSIVE"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown forensic finding kind.",
                supplied_token=supplied,
            ))
        if action == "sample" and args[5] not in {"SUBDIVIDE", "TRANSFER", "CONSUME", "RETURN", "NOT_REQUIRED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown forensic sample action.",
                supplied_token=supplied,
            ))
        if action == "qa" and args[5] not in {"PASS", "CONDITIONAL_PASS", "FAIL"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown forensic quality-review result.",
                supplied_token=supplied,
            ))
    elif definition.token == "arrest":
        action = args[0] if args else ""
        expected = {
            "list": (1, "arrest list"),
            "consider": (7, 'arrest consider <arrest-id> <case-ref> <person-ref> <grounds-ref[,grounds-ref]> <authority-ref> "<purpose>"'),
            "show": (2, "arrest show <arrest-id>"),
            "decide": (5, 'arrest decide <arrest-id> <AUTHORISED|NOT_AUTHORISED|DEFERRED> <decision-ref> "<reason>"'),
            "execute": (4, 'arrest execute <arrest-id> <COMPLETED|FAILED|CANCELLED> "<reason>"'),
            "safeguards": (7, 'arrest safeguards <arrest-id> <notice-ref[,ref]> <support-ref[,ref]|-> <interpreter-ref|-> <welfare-ref|-> "<reason>"'),
            "execution-detail": (6, 'arrest execution-detail <arrest-id> <location-ref> <persons-present-ref[,ref]> <deviation-ref[,ref]|-> "<reason>"'),
            "property": (4, 'arrest property <arrest-id> <personal-property-ref> "<reason>"'),
            "warrant": (8, 'arrest warrant <warrant-id> <case-ref> <target-ref> <PERSON|PREMISES|VEHICLE|PROPERTY> <scope[,scope]> <authority-ref> <expiry-ref>'),
            "warrant-show": (2, "arrest warrant-show <warrant-id>"),
            "warrant-submit": (3, 'arrest warrant-submit <warrant-id> "<reason>"'),
            "warrant-serve": (4, 'arrest warrant-serve <warrant-id> <service-ref> "<reason>"'),
            "warrant-execute": (6, 'arrest warrant-execute <warrant-id> <EXECUTED|PARTIALLY_EXECUTED|UNSUCCESSFUL> <location-ref> <persons-present-ref[,ref]> "<reason>"'),
            "warrant-decide": (4, 'arrest warrant-decide <warrant-id> <ISSUED|PARTIALLY_ISSUED|REFUSED> "<reason>"'),
            "warrant-update": (5, 'arrest warrant-update <warrant-id> <SUSPENDED|REVOKED|EXPIRED|ISSUED> <new-expiry-ref|-> "<reason>"'),
            "search": (7, 'arrest search <search-id> <case-ref> <target-ref> <PERSON|PREMISES|VEHICLE|PROPERTY> <authority-ref> <scope[,scope]>'),
            "search-show": (2, "arrest search-show <search-id>"),
            "search-state": (4, 'arrest search-state <search-id> <AUTHORISED|IN_PROGRESS|COMPLETED|PARTIAL|ABANDONED|CANCELLED> "<reason>"'),
            "seizure": (5, 'arrest seizure <search-id> <BP23-exhibit-ref> <authority-ref> "<reason>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use arrest list|consider|show|decide|execute|safeguards|execution-detail|property|warrant|warrant-submit|warrant-show|warrant-decide|warrant-serve|warrant-execute|warrant-update|search|search-show|search-state|seizure.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Arrest command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "decide" and args[2] not in {"AUTHORISED", "NOT_AUTHORISED", "DEFERRED"}:
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Unknown arrest decision.", supplied_token=supplied))
        if action == "execute" and args[2] not in {"COMPLETED", "FAILED", "CANCELLED"}:
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Unknown arrest execution outcome.", supplied_token=supplied))
        if action == "warrant-execute" and args[2] not in {"EXECUTED", "PARTIALLY_EXECUTED", "UNSUCCESSFUL"}:
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Unknown warrant execution outcome.", supplied_token=supplied))
        if action == "warrant-update" and args[2] not in {"SUSPENDED", "REVOKED", "EXPIRED", "ISSUED"}:
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Unknown warrant lifecycle update.", supplied_token=supplied))
        if action == "warrant-execute" and any(not ref.strip() for ref in args[4].split(",")):
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Persons-present entries must be comma-separated non-empty references.", supplied_token=supplied))
        if action == "safeguards" and any(not ref.strip() for ref in args[2].split(",")):
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Safeguard notice references must be non-empty.", supplied_token=supplied))
        if action == "safeguards" and args[3] != "-" and any(not ref.strip() for ref in args[3].split(",")):
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Safeguard support references must be non-empty.", supplied_token=supplied))
        if action == "execution-detail" and any(not ref.strip() for ref in args[3].split(",")):
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Persons-present entries must be non-empty.", supplied_token=supplied))
        if action == "execution-detail" and args[4] != "-" and any(not ref.strip() for ref in args[4].split(",")):
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Execution deviations must be non-empty.", supplied_token=supplied))
        if action in {"warrant", "search"}:
            kind_index = 4 if action == "warrant" else 4
            if args[kind_index] not in {"PERSON", "PREMISES", "VEHICLE", "PROPERTY"}:
                return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Unknown warrant/search target kind.", supplied_token=supplied))
            refs_index = 5 if action == "warrant" else 6
            if any(not ref.strip() for ref in args[refs_index].split(",")):
                return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Scope entries must be comma-separated non-empty references.", supplied_token=supplied))
        if action == "warrant-decide" and args[2] not in {"ISSUED", "PARTIALLY_ISSUED", "REFUSED"}:
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Unknown warrant decision.", supplied_token=supplied))
        if action == "warrant-update" and args[2] not in {"SUSPENDED", "REVOKED", "EXPIRED", "EXECUTED", "PARTIALLY_EXECUTED", "UNSUCCESSFUL", "ISSUED"}:
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Unknown warrant update.", supplied_token=supplied))
        if action == "search-state" and args[2] not in {"AUTHORISED", "IN_PROGRESS", "COMPLETED", "PARTIAL", "ABANDONED", "CANCELLED"}:
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Unknown search state.", supplied_token=supplied))
    elif definition.token == "custody":
        action = args[0] if args else ""
        expected = {
            "list": (1, "custody list"),
            "intake": (5, "custody intake <custody-id> <completed-arrest-id> <facility-ref> <cell-ref>"),
            "show": (2, "custody show <custody-id>"),
            "check": (5, 'custody check <custody-id> <check-id> <COMPLETED|DECLINED> "<note>"'),
            "contact": (4, "custody contact <custody-id> <contact-ref> <outcome>"),
            "release": (4, 'custody release <custody-id> <authority-ref> "<reason>"'),
            "handover": (4, "custody handover <custody-id> <handover-ref> <incoming-npc-ref>"),
            "handover-ack": (5, "custody handover-ack <custody-id> <handover-ref> <ACCEPTED|REJECTED> <exception-ref|->"),
            "corrections-transfer": (3, "custody corrections-transfer <custody-id> <bp29-execution-id>"),
            "transfer": (5, 'custody transfer <custody-id> <destination-ref> <authority-ref> "<reason>"'),
            "resolve": (7, 'custody resolve <custody-id> <ACCEPTED|REJECTED> <facility-ref|-> <cell-ref|-> <authority-ref> "<reason>"'),
            # BP26 incident controls are dispatched through the BP12 owner adapter.
            "control": (4, 'custody control <custody-id> <HANDOVER|BOOKING|AUTHORITY|PLACEMENT|SAFEGUARDING|SAFEGUARDING_REVIEW|CUSTODY_INCIDENT|HEALTHCARE|ACCESS|VISIT|BP12_ACK|BP12_OUTCOME|ATTENDANCE|ATTENDANCE_RETURN|PROPERTY|MOVEMENT|CLOCK> "<JSON object>'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use custody list|intake|show|check|contact|release|transfer|corrections-transfer|handover|handover-ack|resolve|control.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Custody command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "check" and args[3] not in {"COMPLETED", "DECLINED"}:
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Welfare check must be COMPLETED or DECLINED.", supplied_token=supplied))
        if action == "control":
            if args[2] not in {"HANDOVER", "BOOKING", "AUTHORITY", "PLACEMENT", "SAFEGUARDING", "SAFEGUARDING_REVIEW", "BOOKING_CORRECTION", "CUSTODY_INCIDENT", "HEALTHCARE", "ACCESS", "VISIT", "BP12_ACK", "BP12_OUTCOME", "ATTENDANCE", "ATTENDANCE_RETURN", "PROPERTY", "MOVEMENT", "CLOCK"}:
                return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Unknown custody control kind.", supplied_token=supplied))
            try:
                control_payload = json.loads(args[3])
            except (TypeError, ValueError):
                return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Custody control requires one valid JSON object.", supplied_token=supplied))
            if not isinstance(control_payload, dict):
                return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Custody control payload must be a JSON object.", supplied_token=supplied))
        if action == "resolve" and args[2] not in {"ACCEPTED", "REJECTED"}:
            return CommandParseResult(error=CommandParseError(ParseErrorCode.INVALID_VALUE, "Transfer outcome must be ACCEPTED or REJECTED.", supplied_token=supplied))
    elif definition.token == "legal":
        action = args[0] if args else ""
        expected = {
            "list": (1, "legal list"),
            "create": (7, 'legal create <referral-id> <case-ref> <person-ref> <offence-ref> <source-ref[,source-ref]> "<reason>"'),
            "show": (2, "legal show <referral-id>"),
            "submit": (3, 'legal submit <referral-id> "<reason>"'),
            "decide": (6, 'legal decide <referral-id> <CHARGE|NO_CHARGE|DEFER> <decision-ref> <charge-ref|-> "<reason>"'),
            "disclose": (4, 'legal disclose <referral-id> <source-version-ref> "<reason>"'),
            "file": (5, 'legal file <referral-id> <court-ref> <filing-ref> "<reason>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use legal list|create|show|submit|decide|disclose|file.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Legal command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "create" and any(not ref.strip() for ref in args[5].split(",")):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Source references must be non-empty.",
                supplied_token=supplied,
            ))
        if action == "decide":
            if args[2] not in {"CHARGE", "NO_CHARGE", "DEFER"}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Decision must be CHARGE, NO_CHARGE or DEFER.",
                    supplied_token=supplied,
                ))
            if (args[2] == "CHARGE") != (args[4] != "-"):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Only CHARGE requires a charge reference; use - otherwise.",
                    supplied_token=supplied,
                ))
    elif definition.token == "court":
        action = args[0] if args else ""
        expected = {
            "list": (1, "court list"),
            "receive": (4, "court receive <proceeding-id> <legal-referral-id> <filing-ref>"),
            "show": (2, "court show <proceeding-id>"),
            "hearing": (4, 'court hearing <proceeding-id> <hearing-ref> "<reason>"'),
            "hear": (4, 'court hear <proceeding-id> <HELD|ADJOURNED|CANCELLED> "<reason>"'),
            "material": (5, 'court material <proceeding-id> <source-ref> <RECEIVED|ADMITTED|LIMITED|EXCLUDED|DISPUTED> "<reason>"'),
            "verdict": (5, 'court verdict <proceeding-id> <GUILTY|NOT_GUILTY|DISMISSED|UNRESOLVED> <decision-ref> "<reason>"'),
            "order": (6, 'court order <proceeding-id> <order-ref> <BAIL|REMAND|RELEASE|SENTENCE|OTHER> <sentence-ref|-> "<reason>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use court list|receive|show|hearing|hear|material|verdict|order.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Court command values cannot be blank.",
                supplied_token=supplied,
            ))
        allowed = {
            "hear": (2, {"HELD", "ADJOURNED", "CANCELLED"}),
            "material": (3, {"RECEIVED", "ADMITTED", "LIMITED", "EXCLUDED", "DISPUTED"}),
            "verdict": (2, {"GUILTY", "NOT_GUILTY", "DISMISSED", "UNRESOLVED"}),
            "order": (3, {"BAIL", "REMAND", "RELEASE", "SENTENCE", "OTHER"}),
        }
        if action in allowed:
            index, choices = allowed[action]
            if args[index] not in choices:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Unsupported court outcome value.",
                    supplied_token=supplied,
                ))
        if action == "order" and ((args[3] == "SENTENCE") != (args[4] != "-")):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Only SENTENCE requires a sentence reference; use - otherwise.",
                supplied_token=supplied,
            ))
    elif definition.token == "finance":
        action = args[0] if args else ""
        expected = {
            "list": (1, "finance list"),
            "budget": (7, 'finance budget <budget-ref> <currency> <approved-minor> <authority-ref> <effective-from-tick> <effective-to-tick|->'),
            "budget-show": (2, "finance budget-show <budget-ref>"),
            "commit": (7, 'finance commit <commitment-ref> <budget-ref> <amount-minor> <currency> <source-ref> <authority-ref>'),
            "commit-show": (2, "finance commit-show <commitment-ref>"),
            "close": (4, 'finance close <commitment-ref> <SETTLED|CANCELLED> <authority-ref>'),
            "journal": (7, 'finance journal <journal-ref> <currency> <source-ref> <authority-ref> <account:debit:credit[,account:debit:credit]> "<reason>"'),
            "journal-show": (2, "finance journal-show <journal-ref>"),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use finance list|budget|budget-show|commit|commit-show|close|journal|journal-show.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Finance command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "budget":
            try:
                amount, start = int(args[3]), int(args[5])
                end = None if args[6] == "-" else int(args[6])
                if amount < 0 or start < 0 or (end is not None and end <= start):
                    raise ValueError
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Budget amount and effective ticks are invalid.",
                    supplied_token=supplied,
                ))
        if action == "commit":
            try:
                if int(args[3]) <= 0:
                    raise ValueError
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Commitment amount must be a positive integer minor-unit value.",
                    supplied_token=supplied,
                ))
        if action == "close" and args[2] not in {"SETTLED", "CANCELLED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Commitment outcome must be SETTLED or CANCELLED.",
                supplied_token=supplied,
            ))
        if action == "journal":
            for entry in args[5].split(","):
                parts = entry.split(":")
                if len(parts) != 3 or not parts[0].strip():
                    return CommandParseResult(error=CommandParseError(
                        ParseErrorCode.INVALID_VALUE, "Journal lines must use ACCOUNT:DEBIT: CREDIT comma-separated syntax without spaces in the account reference.",
                        supplied_token=supplied,
                    ))
                try:
                    debit, credit = int(parts[1]), int(parts[2])
                    if debit < 0 or credit < 0:
                        raise ValueError
                except ValueError:
                    return CommandParseResult(error=CommandParseError(
                        ParseErrorCode.INVALID_VALUE, "Journal line amounts must be non-negative integers.",
                        supplied_token=supplied,
                    ))
    elif definition.token == "hr":
        action = args[0] if args else ""
        expected = {
            "list": (1, "hr list"),
            "occupations": (1, "hr occupations [sector-code]"),
            "occupation": (2, "hr occupation <occupation-id>"),
            "roster": (3, "hr roster <employment-ref> <simulation-tick>"),
            "leave": (10, 'hr leave <leave-ref> <employment-ref> <category> <APPROVED|DECLINED> <start-tick> <end-tick> <authority-ref> <policy-ref> "<reason>"'),
            "leave-show": (2, "hr leave-show <leave-ref>"),
            "cancel-leave": (4, 'hr cancel-leave <leave-ref> <authority-ref> "<reason>"'),
            "attendance": (9, 'hr attendance <attendance-ref> <employment-ref> <shift-ref> <status> <reported|verified|disputed|unverified> <start-tick|-> <end-tick|-> "<reason>"'),
            "attendance-show": (2, "hr attendance-show <attendance-ref>"),
            "payroll-check": (2, "hr payroll-check <attendance-ref>"),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use hr list|occupations|occupation|roster|leave|leave-show|cancel-leave|attendance|attendance-show|payroll-check.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if action == "occupations" and len(args) not in {1, 2}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                "Use hr occupations [sector-code].",
                supplied_token=supplied,
            ))
        if len(args) != count and not (action == "occupations" and len(args) == 2):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if action == "roster":
            try:
                roster_tick = int(args[2])
                if roster_tick < 0:
                    raise ValueError
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE,
                    "Roster simulation tick must be a non-negative integer.",
                    supplied_token=supplied,
                ))
        if action == "occupations" and len(args) == 2 and args[1].upper() not in {
            "GOV", "HEA", "EDU", "MAR", "TRA", "CON",
            "MFG", "UTL", "RET", "PRO", "TEC", "FOD",
        }:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unknown sector code. Use GOV HEA EDU MAR TRA CON MFG UTL RET PRO TEC or FOD.",
                supplied_token=supplied,
            ))
        if action == "occupation" and not __import__("re").fullmatch(r"OCC-[A-Z]{3}-[0-9]{3}", args[1]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Use an exact occupation ID such as OCC-RET-001.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "HR command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "leave":
            if args[3] not in {"annual", "personal", "training", "public_service", "other"} or args[4] not in {"APPROVED", "DECLINED"}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Unsupported leave category or decision.",
                    supplied_token=supplied,
                ))
            try:
                start, end = int(args[5]), int(args[6])
                if start < 0 or end <= start:
                    raise ValueError
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Leave ticks must form a valid non-negative interval.",
                    supplied_token=supplied,
                ))
        if action == "attendance":
            if args[4] not in {"present", "late", "early_departure", "absent", "excused", "unverified"}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Unsupported attendance status.",
                    supplied_token=supplied,
                ))
            if args[5] not in {"reported", "verified", "disputed", "unverified"}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Unsupported attendance verification.",
                    supplied_token=supplied,
                ))
            if (args[6] == "-") != (args[7] == "-"):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Actual start and end ticks must both be supplied or both be -.",
                    supplied_token=supplied,
                ))
            if args[6] != "-":
                try:
                    start, end = int(args[6]), int(args[7])
                    if start < 0 or end < start:
                        raise ValueError
                except ValueError:
                    return CommandParseResult(error=CommandParseError(
                        ParseErrorCode.INVALID_VALUE, "Actual attendance ticks must be valid non-negative ticks.",
                        supplied_token=supplied,
                    ))
    elif definition.token == "academy":
        action = args[0] if args else "overview"
        expected = {
            "overview": (0, 0, "academy"),
            "my-training": (0, 0, "academy my-training"),
            "instructor": (3, 3, 'academy instructor <person-ref> <activity> "<message>"'),
            "graduation-summary": (1, 1, "academy graduation-summary <cohort-id>"),
            "schools": (0, 0, "academy schools"),
            "school": (1, 1, "academy school <school-ref>"),
            "curriculum": (0, 0, "academy curriculum"),
            "skills": (0, 1, "academy skills [department-ref]"),
            "skill": (1, 1, "academy skill <skill-ref>"),
            "skill-scenarios": (1, 1, "academy skill-scenarios <skill-ref>"),
            "fitness": (0, 0, "academy fitness"),
            "fitness-session": (3, 3, "academy fitness-session <person-ref> <programme-ref> <score-0-100>"),
            "university-timetable": (0, 0, "academy university-timetable"),
            "governance": (0, 0, "academy governance"),
            "courses": (0, 1, "academy courses [school-ref|category:<category>|cadre:<cadre>]"),
            "course": (1, 1, "academy course <course-ref>"),
            "eligibility": (5, 5, "academy eligibility <person-ref> <age> <service-years> <cadre> <authority-ref>"),
            "qualification-action": (5, 5, 'academy qualification-action <record-id> <SUSPEND|REVOKE|REINSTATE> <authority-ref> <evidence-ref> "<reason>"'),
            "handoff-show": (1, 1, "academy handoff-show <learner-record-id>"),
            "remedial": (4, 4, 'academy remedial <failed-record-id> <new-record-id> <authority-ref> "<reason>"'),
            "appeal": (4, 4, 'academy appeal <failed-record-id> <appeal-ref> <authority-ref> "<reason>"'),
            "appeal-decision": (4, 4, 'academy appeal-decision <appeal-ref> <UPHOLD|REASSESS|OVERTURN> <authority-ref> "<reason>"'),
            "enrol": (3, 3, "academy enrol <record-id> <person-ref> <course-ref>"),
            "cadres": (0, 0, "academy cadres"),
            "staff": (0, 1, "academy staff [<staff-post-or-npc-ref>]"),
            "timetable": (1, 1, "academy timetable <school-ref>"),
            "pathway": (2, 2, "academy pathway <person-ref> <school-ref>"),
            "npc-cycle": (1, 1, "academy npc-cycle <month>"),
            "mandatory": (0, 0, "academy mandatory"),
            "practicals": (0, 1, "academy practicals [RANGE_SIMULATOR|DRONE_SIMULATOR]"),
            "exercise": (4, 4, 'academy exercise <RANGE|DRONE> <exercise-ref> <score-0-100> "<notes>"'),
            "calendar": (1, 1, "academy calendar <month>"),
            "obligations": (2, 2, "academy obligations <person-ref> <cadre>"),
            "obligation-show": (1, 1, "academy obligation-show <person-ref>"),
            "obligation-book": (2, 2, "academy obligation-book <person-ref> <requirement-ref>"),
            "obligation-result": (3, 3, "academy obligation-result <person-ref> <requirement-ref> <PASS|FAIL|DEFERRED>"),
            "credit": (1, 1, "academy credit <qualified-training-record-id>"),
            "transcript": (1, 1, "academy transcript <person-ref>"),
            "notifications": (1, 1, "academy notifications <person-ref>"),
            "honours-refer": (5, 5, 'academy honours-refer <referral-ref> <operation-ref> <person-ref> <award-class> "<reason>"'),
            "honours-show": (1, 1, "academy honours-show <referral-ref>"),
            "honours-assess": (5, 5, 'academy honours-assess <referral-ref> <contribution-0-100> <criteria-0-100> <assessor-ref> "<notes>"'),
            "honours-issue": (4, 4, 'academy honours-issue <referral-ref> <authority-ref> <citation> "<reason>"'),
            "recruit-start": (2, 2, "academy recruit-start <cohort-id> <person-ref>"),
            "recruit-show": (1, 1, "academy recruit-show <cohort-id>"),
            "recruit-month": (2, 2, "academy recruit-month <cohort-id> <months-1-6>"),
            "recruit-practical": (5, 5, 'academy recruit-practical <cohort-id> <category> <score-0-100> <assessor-ref> "<notes>"'),
            "recruit-graduate": (3, 3, 'academy recruit-graduate <cohort-id> <authority-ref> "<reason>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use academy my-training|instructor|schools|school|curriculum|courses|course|enrol|cadres|staff|timetable|pathway|npc-cycle|mandatory|practicals|exercise|obligations|credit|transcript|honours or recruit progression commands.",
                supplied_token=supplied,
            ))
        minimum, maximum, grammar = expected[action]
        supplied_count = len(args[1:])
        if supplied_count < minimum or supplied_count > maximum:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Academy command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action in {"exercise", "fitness-session"} and args[3] not in {str(x) for x in range(101)}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Exercise score must be a whole number from 0 to 100.",
                supplied_token=supplied,
            ))
        if action == "recruit-month" and args[2] not in {"1", "2", "3", "4", "5", "6"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Advance between 1 and 6 whole programme months.",
                supplied_token=supplied,
            ))
        if action == "recruit-practical" and args[3] not in {str(x) for x in range(101)}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Practical score must be a whole number from 0 to 100.",
                supplied_token=supplied,
            ))
        if action == "npc-cycle" and (not args[1].isdigit() or int(args[1]) < 1):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "NPC cycle month must be a positive whole number.",
                supplied_token=supplied,
            ))
        if action == "calendar" and (not args[1].isdigit() or int(args[1]) < 1):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Academy calendar month must be a positive whole number.",
                supplied_token=supplied,
            ))
        if action in {"honours-assess", "exercise"}:
            score_indexes = (2, 3) if action == "honours-assess" else (3,)
            if any(args[index] not in {str(x) for x in range(101)} for index in score_indexes):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Assessment scores must be whole numbers from 0 to 100.",
                    supplied_token=supplied,
                ))
        if action == "obligation-result" and args[3] not in {"PASS", "FAIL", "DEFERRED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Outcome must be PASS, FAIL or DEFERRED.",
                supplied_token=supplied,
            ))
        if action == "honours-refer" and args[4] not in {
            "MERIT", "DISTINGUISHED_SERVICE", "BRAVERY", "LIFESAVING", "COMMENDATION", "TEAMWORK"
        }:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported honours award class.",
                supplied_token=supplied,
            ))
    elif definition.token == "training":
        action = args[0] if args else ""
        expected = {
            "list": (1, "training list"),
            "course": (8, 'training course <course-ref> <version> <title> <approval-ref> <qualification-ref|-> <qualification-version|-> "<reason>"'),
            "enrol": (6, 'training enrol <record-id> <person-ref> <course-ref> <course-version> "<reason>"'),
            "show": (2, "training show <record-id>"),
            "attendance": (5, 'training attendance <record-id> <session-ref> <ATTENDED|MISSED> "<reason>"'),
            "complete": (4, 'training complete <record-id> <completion-authority-ref> "<reason>"'),
            "assess": (7, 'training assess <record-id> <assessment-ref> <PASS|FAIL|DEFERRED> <evidence-ref> <assessor-ref> "<reason>"'),
            "award": (7, 'training award <record-id> <award-ref> <authority-ref> <issuer-ref> <valid-to-tick|-> "<reason>"'),
            "withdraw": (4, 'training withdraw <record-id> <authority-ref> "<reason>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use training list|course|enrol|show|attendance|complete|assess|award|withdraw.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Training command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "course" and ((args[5] == "-") != (args[6] == "-")):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Qualification reference and version must both be supplied or both be -.",
                supplied_token=supplied,
            ))
        if action == "attendance" and args[3] not in {"ATTENDED", "MISSED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Attendance must be ATTENDED or MISSED.",
                supplied_token=supplied,
            ))
        if action == "assess" and args[3] not in {"PASS", "FAIL", "DEFERRED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Assessment must be PASS, FAIL or DEFERRED.",
                supplied_token=supplied,
            ))
        if action == "award" and args[5] != "-":
            try:
                expiry = int(args[5])
                if expiry < 0:
                    raise ValueError
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Qualification expiry must be a non-negative tick or -.",
                    supplied_token=supplied,
                ))
    elif definition.token == "standards":
        action = args[0] if args else ""
        expected = {
            "list": (1, "standards list"),
            "create": (5, 'standards create <matter-id> <COMPLAINT|INTERNAL_REFERRAL> <subject-ref[,subject-ref]> "<reason>"'),
            "show": (2, "standards show <matter-id>"),
            "allegation": (4, 'standards allegation <matter-id> <allegation-ref> "<reason>"'),
            "source": (4, 'standards source <matter-id> <source-ref> "<reason>"'),
            "status": (4, 'standards status <matter-id> <new-status> "<reason>"'),
            "finding": (7, 'standards finding <matter-id> <allegation-ref> <SUBSTANTIATED|NOT_SUBSTANTIATED|INCONCLUSIVE> <source-ref[,source-ref]> "<rationale>" "<reason>"'),
            "outcome": (5, 'standards outcome <matter-id> <NO_ACTION|GUIDANCE|REFERRAL_TO_DISCIPLINE|REMEDIAL_RECOMMENDATION> <authority-ref> "<reason>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use standards list|create|show|allegation|source|status|finding|outcome.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Professional-standards command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "create" and args[2] not in {"COMPLAINT", "INTERNAL_REFERRAL"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Matter type must be COMPLAINT or INTERNAL_REFERRAL.",
                supplied_token=supplied,
            ))
        if action == "create" and any(not item.strip() for item in args[3].split(",")):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Subject references must be comma-separated and non-empty.",
                supplied_token=supplied,
            ))
        if action == "status" and args[2] not in {"SCREENING", "ACCEPTED", "REFERRED", "CLOSED", "INVESTIGATING", "REVIEW", "DECIDED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported standards matter status.",
                supplied_token=supplied,
            ))
        if action == "finding":
            if args[3] not in {"SUBSTANTIATED", "NOT_SUBSTANTIATED", "INCONCLUSIVE"}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Unsupported professional-standards finding.",
                    supplied_token=supplied,
                ))
            if any(not item.strip() for item in args[4].split(",")):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Finding source references must be comma-separated and non-empty.",
                    supplied_token=supplied,
                ))
        if action == "outcome" and args[2] not in {"NO_ACTION", "GUIDANCE", "REFERRAL_TO_DISCIPLINE", "REMEDIAL_RECOMMENDATION"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported professional-standards outcome.",
                supplied_token=supplied,
            ))
    elif definition.token == "governance":
        action = args[0] if args else ""
        expected = {
            "list": (1, "governance list"),
            "record": (7, 'governance record <decision-id> <type> <scope-ref> <APPROVED|APPROVED_WITH_CONDITIONS|REFUSED|DEFERRED> <authority-ref> "<reason>"'),
            "show": (2, "governance show <decision-id>"),
            "status": (5, 'governance status <decision-id> <new-status> <authority-ref> "<reason>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use governance list|record|show|status.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Governance command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "record" and args[4] not in {"APPROVED", "APPROVED_WITH_CONDITIONS", "REFUSED", "DEFERRED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported governance decision status.",
                supplied_token=supplied,
            ))
        if action == "status" and args[2] not in {"APPROVED", "APPROVED_WITH_CONDITIONS", "REFUSED", "DEFERRED", "SUSPENDED", "REVOKED"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Unsupported governance status transition.",
                supplied_token=supplied,
            ))
    elif definition.token == "corrections":
        action = args[0] if args else ""
        expected = {
            "list": (1, "corrections list"),
            "receive": (8, 'corrections receive <execution-id> <proceeding-id> <person-ref> <sentence-ref> <CUSTODIAL|COMMUNITY> <facility-ref|-> "<reason>"'),
            "show": (2, "corrections show <execution-id>"),
            "admit": (4, 'corrections admit <execution-id> <admission-ref> "<reason>"'),
            "supervise": (4, 'corrections supervise <execution-id> <supervision-ref> "<reason>"'),
            "complete": (4, 'corrections complete <execution-id> <authority-ref> "<reason>"'),
            "release": (5, 'corrections release <execution-id> <release-ref> <court-release-order-ref> "<reason>"'),
        }
        if action not in expected:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use corrections list|receive|show|admit|supervise|complete|release.",
                supplied_token=supplied,
            ))
        count, grammar = expected[action]
        if len(args) != count:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, f"Use {grammar}.",
                supplied_token=supplied,
            ))
        if any(not value.strip() for value in args[1:]):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Corrections command values cannot be blank.",
                supplied_token=supplied,
            ))
        if action == "receive":
            if args[5] not in {"CUSTODIAL", "COMMUNITY"}:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Sentence type must be CUSTODIAL or COMMUNITY.",
                    supplied_token=supplied,
                ))
            if (args[5] == "CUSTODIAL") != (args[6] != "-"):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE,
                    "CUSTODIAL requires a facility reference; COMMUNITY must use -.",
                    supplied_token=supplied,
                ))
    elif definition.token == "case":
        action = args[0] if args else ""
        if action == "show" and len(args) != 2:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                "Use case show <case-id>.",
                supplied_token=supplied,
            ))
        if action == "assign":
            if len(args) != 7 or any(not value.strip() for value in args[1:]):
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_ARGUMENT_COUNT,
                    'Use case assign <case-id> <expected-owner-ref|-> <new-owner-ref> "reason" <source-ref> <idempotency-key>.',
                    supplied_token=supplied,
                ))
            if args[2] == args[3]:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE,
                    "The new case owner must differ from the expected current owner.",
                    supplied_token=supplied,
                ))
        if action not in {"show", "assign"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use case show|assign.",
                supplied_token=supplied,
            ))
    elif definition.token == "mail":
        action = args[0] if args else "inbox"
        if action in {"inbox", "sent", "archived", "notifications", "drafts"} and len(args) != 1 and not (not args and action == "inbox"):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                f"mail {action} accepts no additional arguments.",
                supplied_token=supplied,
            ))
        if action == "directory" and len(" ".join(args[1:])) > 80:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE, "Personnel directory search is limited to 80 characters.",
                supplied_token=supplied,
            ))
        if action in {"open", "read", "archive"} and len(args) != 2:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                f"Use mail {action} <message-uuid>.",
                supplied_token=supplied,
            ))
        if action in {"send", "draft"} and (len(args) != 4 or not args[1].strip() or not args[2].strip() or not args[3].strip()):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                f'Use mail {action} <person-ref> "subject" "message".',
                supplied_token=supplied,
            ))
        if action == "send-draft" and len(args) != 2:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT, "Use mail send-draft <message-uuid>.",
                supplied_token=supplied,
            ))
        if action == "send-draft" and len(args) == 2:
            from uuid import UUID
            try:
                UUID(args[1])
            except ValueError:
                return CommandParseResult(error=CommandParseError(
                    ParseErrorCode.INVALID_VALUE, "Draft reference must be a UUID.",
                    supplied_token=supplied,
                ))
        if action not in {"inbox", "sent", "archived", "notifications", "drafts", "directory", "open", "read", "archive", "send", "draft", "send-draft"}:
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_VALUE,
                "Use mail directory|inbox|notifications|sent|archived|drafts|open|read|archive|draft|send|send-draft.",
                supplied_token=supplied,
            ))
    elif definition.token == "dispatch":
        valid_actions = {"assign", "arrive", "begin", "finish", "clear", "stand_down", "available", "issue", "acknowledge", "mobilise", "start", "complete", "cancel", "refuse", "reassign"}
        if args and (len(args) != 2 or args[0] not in valid_actions or not args[1].strip()):
            return CommandParseResult(error=CommandParseError(
                ParseErrorCode.INVALID_ARGUMENT_COUNT,
                "Use dispatch assign <incident-id> or dispatch issue|acknowledge|mobilise|start|complete|stand_down|cancel|refuse|reassign <deployment-id>.",
                supplied_token=supplied,
            ))
    elif args:
        return CommandParseResult(error=CommandParseError(
            ParseErrorCode.INVALID_ARGUMENT_COUNT,
            f"{definition.token} takes no arguments.",
            supplied_token=supplied,
        ))

    return CommandParseResult(command=ParsedPlayerCommand(
        definition=definition, arguments=args, original_text=text
    ))
