/**
 * TypeScript mirror of runtime/player_commands.py's canonical command catalogue.
 *
 * This is metadata only: execution, argument validation, authorization and audit
 * remain with the existing Python runtime until their TypeScript replacements
 * pass parity tests. Keep the 42 tokens and policy metadata in sync with Python.
 */

export type PlayerCommandClass =
  | "read_only"
  | "presentation_state"
  | "domain_runtime_mutation";

export interface PlayerCommandDefinition {
  readonly commandId: `player.${string}.v1`;
  readonly token: string;
  readonly purpose: string;
  readonly owner: string;
  readonly argumentGrammar: string;
  readonly classification: PlayerCommandClass;
  readonly permissionAction: string;
  readonly confirmationRequired: boolean;
  readonly mayAdvanceTime: boolean;
}

function define(
  token: string,
  purpose: string,
  owner: string,
  classification: PlayerCommandClass,
  argumentGrammar = "no arguments",
  permissionAction = `player.command.${token}`,
  mayAdvanceTime = false,
  confirmationRequired = false
): PlayerCommandDefinition {
  return Object.freeze({
    commandId: `player.${token}.v1` as const,
    token,
    purpose,
    owner,
    argumentGrammar,
    classification,
    permissionAction,
    confirmationRequired,
    mayAdvanceTime
  });
}

export const PLAYER_COMMANDS = Object.freeze([
  define("help", "Show available commands", "BP-40 Interface", "read_only"),
  define("bingo", "Reveal hidden case truth on exact player request", "BP-01 Foundations", "read_only", "no arguments", "reveal_hidden_truth"),
  define("status", "Show runtime and simulation clock", "BP-40 Interface", "read_only"),
  define("profile", "Show the active player profile", "BP-40 Interface", "read_only"),
  define("recruit", "Request entry as a recruit", "BP-04 Recruitment", "domain_runtime_mutation"),
  define("career", "Inspect recruit intake and career status", "BP-04 Personnel", "read_only"),
  define("start", "Enter active play", "BP-40 Runtime Lifecycle", "domain_runtime_mutation"),
  define("pause", "Pause the simulation", "BP-40 Runtime Lifecycle", "domain_runtime_mutation"),
  define("resume", "Resume active play", "BP-40 Runtime Lifecycle", "domain_runtime_mutation"),
  define("quit", "Leave the game; world time stops", "BP-40 Runtime Lifecycle", "domain_runtime_mutation"),
  define("home", "Show the player home / shift desk", "BP-40 Interface", "presentation_state"),
  define("workspaces", "List all workspaces", "BP-40 Interface", "read_only"),
  define("workspace", "Select an exact workspace ID", "BP-40 Interface", "presentation_state", "one exact workspace ID"),
  define("back", "Return to the previous workspace", "BP-40 Interface", "presentation_state"),
  define("where", "Show current workspace and selected-record state", "BP-40 Interface", "read_only"),
  define("find", "Search public property, address or business records", "BP-04 Property Lookup", "read_only", "address|property|business plus search text"),
  define("inspect", "Inspect one property, address, building, premises, unit, access point, business or establishment", "BP-04 Property Lookup", "read_only", "one entity type and one stable ID"),
  define("navigate", "Preview a route on the accepted BP02 road graph without moving the player", "BP-02 City Geography", "read_only", "road <atlas-road-name> or car|walk plus exact origin and destination IDs", "player.command.find"),
  define("travel", "Move the player along accepted BP02 road segments using the shared BP37 clock", "BP-02 / BP-35 / BP-37", "domain_runtime_mutation", "start car|walk <origin-id> <destination-id> <journey-uuid> | continue|stop <journey-uuid> | status", "player.command.travel", true),
  define("dispatch", "View the dispatch board, assign a ready unit, or progress a deployment", "BP-11 Dispatch", "domain_runtime_mutation", "assign <incident-id> or deployment lifecycle action plus deployment ID"),
  define("investigation", "Open and manage player-directed investigative work", "BP-16 Investigation", "domain_runtime_mutation", "list|create|show|report|lead|task|request|dispatch|progress"),
  define("interview", "Create and manage text-first interview records", "BP-19 Interviews", "domain_runtime_mutation", "list|create|show|start|pause|resume|turn|npc-turn|role|notice|derivative|translation|dispute|complete"),
  define("surveillance", "Record fictional surveillance operations and observations", "BP-20 Surveillance", "domain_runtime_mutation", "list|create|show|authorize|start|pause|resume|complete|cancel|source|source-status|observe|link|summary|coverage"),
  define("intelligence", "Record and review fictional intelligence reports", "BP-21 Intelligence", "domain_runtime_mutation", "list|receive|show|evaluate|link|supersede|withdraw|product|disseminate"),
  define("scene", "Manage fictional crime-scene records", "BP-22 Crime Scenes", "domain_runtime_mutation", "list|create|show|state|access|area|area-status|note|recovery"),
  define("evidence", "Register fictional exhibits and track custody", "BP-23 Evidence Management", "domain_runtime_mutation", "list|register|show|custody|transfer|accept|reject|condition|package|forensic-submit|forensic-return|quarantine"),
  define("forensics", "Manage fictional forensic examinations and reports", "BP-24 Forensic Examination", "domain_runtime_mutation", "list|request|show|status|finding|report|addendum"),
  define("arrest", "Manage fictional arrests, warrants, searches and seizure links", "BP-25 Arrests and Warrants", "domain_runtime_mutation", "list|consider|show|decide|execute|warrant|search"),
  define("custody", "Manage fictional custody handover, detention and release", "BP-26 Custody and Detention", "domain_runtime_mutation", "list|intake|show|check|contact|release|transfer|resolve"),
  define("legal", "Manage fictional legal referrals, charge decisions and court filing", "BP-27 Legal Processes", "domain_runtime_mutation", "list|create|show|submit|decide|disclose|file"),
  define("court", "Manage fictional court hearings, material, verdicts and orders", "BP-28 Courts and Outcomes", "domain_runtime_mutation", "list|receive|show|hearing|hear|material|verdict|order"),
  define("corrections", "Execute fictional court sentences and correctional orders", "BP-29 Corrections", "domain_runtime_mutation", "list|receive|show|admit|supervise|complete|release"),
  define("governance", "Record and review fictional department governance decisions", "BP-30 Department Governance", "domain_runtime_mutation", "list|record|show|status"),
  define("standards", "Manage fictional professional-standards complaints and findings", "BP-31 Professional Standards", "domain_runtime_mutation", "list|create|show|allegation|source|status|finding|outcome"),
  define("academy", "Explore and participate in the Saltwater Police Academy", "BP-32 Police Academy", "domain_runtime_mutation", "schools|courses|cadres|mandatory|practicals|recruit progression|simulator exercises"),
  define("training", "Manage fictional police courses, attendance, assessment and qualifications", "BP-32 Training and Development", "domain_runtime_mutation", "list|course|enrol|show|attendance|complete|assess|award"),
  define("hr", "Browse civilian occupations and manage employment leave and attendance", "BP-33 Human Resources", "domain_runtime_mutation", "occupations [sector-code]|occupation <occupation-id>|list|leave|leave-show|cancel-leave|attendance|attendance-show|payroll-check"),
  define("finance", "Manage fictional budgets, commitments and balanced journals", "BP-34 Finance and Procurement", "domain_runtime_mutation", "list|budget|budget-show|commit|commit-show|close|journal|journal-show"),
  define("resources", "Read BP09 unit resource readiness and inventory", "BP-09 Police Resources", "read_only", "readiness|inventory <unit-id>", "bp09.resources.command"),
  define("chief", "View renewal offers and manage Chief succession", "BP-05 Command", "domain_runtime_mutation", "[status|accept|reject|selection|interview <personnel-id> <six scores>|appoint]"),
  define("mail", "Use the BP41 internal departmental mailbox", "BP-41 Notifications and Reporting", "domain_runtime_mutation", "directory [search]|inbox|sent|read <message-uuid>|archive <message-uuid>|send <person-ref> <quoted-subject> <quoted-message>"),
  define("case", "Inspect cases and assign case ownership", "BP-15 Case Management", "domain_runtime_mutation", "show <case-id>|assign <case-id> <expected-owner-ref|-> <new-owner-ref> \"reason\" <source-ref> <idempotency-key>")
] as const satisfies readonly PlayerCommandDefinition[]);

export type PlayerCommandToken = typeof PLAYER_COMMANDS[number]["token"];

export const PLAYER_COMMAND_BY_TOKEN: ReadonlyMap<string, PlayerCommandDefinition> =
  new Map(PLAYER_COMMANDS.map((command) => [command.token, command]));

export const PLAYER_COMMAND_IDS: ReadonlySet<string> =
  new Set(PLAYER_COMMANDS.map((command) => command.commandId));

if (
  PLAYER_COMMANDS.length !== 42 ||
  PLAYER_COMMAND_BY_TOKEN.size !== PLAYER_COMMANDS.length ||
  PLAYER_COMMAND_IDS.size !== PLAYER_COMMANDS.length
) {
  throw new Error("Saltwater player command catalogue must contain 42 unique commands and IDs.");
}

export function getPlayerCommand(token: string): PlayerCommandDefinition | undefined {
  return PLAYER_COMMAND_BY_TOKEN.get(token);
}
