import { PLAYER_COMMAND_BY_TOKEN } from "./player-commands.js";

/**
 * Parsing primitives for the TypeScript Saltwater command boundary.
 *
 * This module deliberately does not dispatch commands or authorize actions.
 * The full command-specific validator is being ported in separately tested
 * stages; production routing remains on the Python runtime until parity.
 */

export type TokenizeError = "malformed_syntax";

export type TokenizeResult =
  | { readonly ok: true; readonly tokens: readonly string[] }
  | { readonly ok: false; readonly error: TokenizeError };

/**
 * POSIX-style shell tokenization for the command forms used by Saltwater.
 * Supports whitespace separation, single/double quotes and backslash escapes.
 * Empty quoted strings remain explicit arguments, matching shlex.split.
 */
export function tokenizePlayerCommand(input: string): TokenizeResult {
  const tokens: string[] = [];
  let token = "";
  let tokenStarted = false;
  let quote: "'" | '"' | null = null;
  let escaped = false;

  for (let index = 0; index < input.length; index += 1) {
    const char = input[index];

    if (escaped) {
      token += char;
      tokenStarted = true;
      escaped = false;
      continue;
    }

    if (quote === "'") {
      if (char === "'") quote = null;
      else token += char;
      tokenStarted = true;
      continue;
    }

    if (quote === '"') {
      if (char === '"') {
        quote = null;
      } else if (char === "\\") {
        const next = input[index + 1];
        if (next === '"' || next === "\\") {
          escaped = true;
        } else {
          token += char;
        }
      } else {
        token += char;
      }
      tokenStarted = true;
      continue;
    }

    if (char === "'" || char === '"') {
      quote = char;
      tokenStarted = true;
    } else if (char === "\\") {
      escaped = true;
      tokenStarted = true;
    } else if (/\s/.test(char)) {
      if (tokenStarted) {
        tokens.push(token);
        token = "";
        tokenStarted = false;
      }
    } else {
      token += char;
      tokenStarted = true;
    }
  }

  if (escaped || quote !== null) {
    return { ok: false, error: "malformed_syntax" };
  }
  if (tokenStarted) tokens.push(token);
  return { ok: true, tokens: Object.freeze(tokens) };
}

/** Hidden truth is revealed only by the exact standalone canonical trigger. */
export function isExactHiddenTruthRevealTrigger(input: unknown): boolean {
  return typeof input === "string" && input === "bingo";
}

export type PlayerCommandParseErrorCode =
  | "empty_input"
  | "malformed_syntax"
  | "unknown_command"
  | "missing_argument"
  | "invalid_argument_count"
  | "invalid_value";

export interface LexedPlayerCommand {
  readonly originalText: string;
  readonly suppliedToken: string;
  readonly normalizedToken: string;
  readonly arguments: readonly string[];
}

/**
 * Lexes one command and applies only the shared top-level command-name rules.
 * It is intentionally not a substitute for the full Python validator yet.
 */
export function lexPlayerCommand(input: string): 
  | { readonly ok: true; readonly value: LexedPlayerCommand }
  | { readonly ok: false; readonly error: PlayerCommandParseErrorCode } {
  if (typeof input !== "string" || input.trim().length === 0) {
    return { ok: false, error: "empty_input" };
  }
  const tokenized = tokenizePlayerCommand(input);
  if (!tokenized.ok) return { ok: false, error: "malformed_syntax" };
  if (tokenized.tokens.length === 0) return { ok: false, error: "empty_input" };

  const [suppliedToken, ...args] = tokenized.tokens;
  return {
    ok: true,
    value: Object.freeze({
      originalText: input,
      suppliedToken,
      normalizedToken: suppliedToken.toLocaleLowerCase("en-US"),
      arguments: Object.freeze(args)
    })
  };
}

/** Match Python's optional canonical spacing/token gate without rewriting input. */
export function hasCanonicalPlayerCommandForm(input: string, tokens: readonly string[]): boolean {
  return input === input.trim() &&
    input === tokens.join(" ") &&
    tokens.length > 0 &&
    input.split(/\s+/)[0] === tokens[0];
}


export interface PlayerCommandValidationError {
  readonly code: PlayerCommandParseErrorCode;
  readonly message: string;
  readonly suppliedToken: string;
}

export type PlayerCommandValidationResult =
  | { readonly ok: true; readonly token: string; readonly arguments: readonly string[] }
  | { readonly ok: false; readonly error: PlayerCommandValidationError };

const WORKSPACE_IDS = new Set([
  "home", "operations", "cases", "people", "evidence-scenes",
  "department", "legal-custody", "resources-finance",
  "reports-notifications", "system-status"
]);
const INSPECT_ENTITY_TYPES = new Set([
  "property", "address", "building", "premises", "unit",
  "access_point", "business", "establishment"
]);
const UUID_PATTERN = /^(?:[0-9a-fA-F]{32}|[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}|\{[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\}|urn:uuid:[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12})$/;

function validationFailure(
  code: PlayerCommandParseErrorCode,
  message: string,
  suppliedToken: string
): PlayerCommandValidationResult {
  return { ok: false, error: Object.freeze({ code, message, suppliedToken }) };
}

/**
 * Validates the first four BP04/BP02 command families whose rules have been
 * directly compared with runtime/player_commands.py. Other command families
 * intentionally return unsupported here; they are not considered validated.
 */
export function validatePlayerCommandArguments(
  token: string,
  args: readonly string[],
  suppliedToken = token
): PlayerCommandValidationResult {
  const known = PLAYER_COMMAND_BY_TOKEN.get(token);
  if (!known) {
    return validationFailure("unknown_command", `Unknown command: ${suppliedToken}. Type help.`, suppliedToken);
  }

  const noArgumentCommands = new Set(["help","status","profile","recruit","career","start","pause","resume","quit","home","workspaces","back","where","bingo"]);
  if (noArgumentCommands.has(token)) {
    if (args.length !== 0) return validationFailure("invalid_argument_count", `${token} takes no arguments.`, suppliedToken);
    return { ok: true, token, arguments: Object.freeze([]) };
  }

  if (token === "workspace") {
    if (args.length === 0) return validationFailure("missing_argument", "Use workspace <exact-id>. Type workspaces.", suppliedToken);
    if (args.length !== 1) return validationFailure("invalid_argument_count", "workspace accepts exactly one workspace ID.", suppliedToken);
    if (!WORKSPACE_IDS.has(args[0])) return validationFailure("invalid_value", `Unknown workspace ID: ${args[0]}`, suppliedToken);
  } else if (token === "find") {
    if (args.length === 0) return validationFailure("missing_argument", "Use find address|property|business <search text>.", suppliedToken);
    if (!new Set(["address", "property", "business"]).has(args[0])) {
      return validationFailure("invalid_value", "find supports address, property or business.", suppliedToken);
    }
    if (args.length < 2) return validationFailure("missing_argument", "Use find <type> <search text>.", suppliedToken);
    if (args.slice(1).join(" ").trim().length < 2) {
      return validationFailure("invalid_value", "Search text must contain at least two characters.", suppliedToken);
    }
  } else if (token === "inspect") {
    if (args.length !== 2) {
      return validationFailure("invalid_argument_count", "Use inspect <entity-type> <stable-id>.", suppliedToken);
    }
    if (!INSPECT_ENTITY_TYPES.has(args[0])) {
      return validationFailure("invalid_value", "Unsupported BP04 entity type.", suppliedToken);
    }
  } else if (token === "navigate") {
    if (args.length === 2 && args[0] === "road") {
      if (!args[1].trim() || args[1].length > 120) {
        return validationFailure("invalid_value", "Enter an atlas road name (maximum 120 characters).", suppliedToken);
      }
    } else if (args.length === 3) {
      if (args[0] !== "car" && args[0] !== "walk") {
        return validationFailure("invalid_value", "Route preview supports car or walk.", suppliedToken);
      }
      if (args.slice(1).some(value => !value.trim() || value.length > 160)) {
        return validationFailure("invalid_value", "Enter exact canonical BP02 endpoint IDs (maximum 160 characters).", suppliedToken);
      }
    } else {
      return validationFailure(
        "invalid_argument_count",
        'Use navigate road "exact atlas road name" or navigate car|walk <origin-id> <destination-id>.',
        suppliedToken
      );
    }
  } else if (token === "travel") {
    const action = args[0] ?? "";
    if (action === "status" && args.length === 1) {
      // Valid status query.
    } else if (action === "start" && args.length === 5) {
      if (args[1] !== "car" && args[1] !== "walk") {
        return validationFailure("invalid_value", "Travel supports car or walk.", suppliedToken);
      }
      if (args.slice(2, 4).some(value => !value.trim() || value.length > 160)) {
        return validationFailure("invalid_value", "Enter exact BP02 origin and destination IDs.", suppliedToken);
      }
      if (!UUID_PATTERN.test(args[4])) {
        return validationFailure("invalid_value", "Journey reference must be a UUID.", suppliedToken);
      }
    } else if ((action === "continue" || action === "stop") && args.length === 2) {
      if (!UUID_PATTERN.test(args[1])) {
        return validationFailure("invalid_value", "Journey reference must be a UUID.", suppliedToken);
      }
    } else {
      return validationFailure(
        "invalid_argument_count",
        "Use travel start car|walk <origin-id> <destination-id> <journey-uuid>, travel continue|stop <journey-uuid>, or travel status.",
        suppliedToken
      );
    }
  } else if (token === "resources") {
    if (args.length !== 2) {
      return validationFailure("invalid_argument_count", "Use resources readiness|inventory <unit-id>.", suppliedToken);
    }
    if (args[0] !== "readiness" && args[0] !== "inventory") {
      return validationFailure("invalid_value", "Resources supports readiness or inventory.", suppliedToken);
    }
    if (!/^[A-Z0-9][A-Z0-9_-]{0,119}$/.test(args[1])) {
      return validationFailure("invalid_value", "Enter an exact canonical unit ID.", suppliedToken);
    }
  } else {
    const additional = validateAdditionalCommand(token, args, suppliedToken);
    if (additional) return additional;
    return validationFailure("invalid_value", `The ${token} command validator has not yet been ported.`, suppliedToken);
  }

  return {
    ok: true,
    token,
    arguments: Object.freeze([...args])
  };
}


const ACTION_COUNTS: Record<string, Readonly<Record<string, number>>> = {
  investigation: { list:1, create:4, show:2, report:3, lead:5, task:4, request:8, dispatch:4, progress:7 },
  intelligence: { list:1, receive:7, show:2, evaluate:7, link:4, supersede:3, withdraw:3, product:11, disseminate:6 },
  scene: { list:1, create:6, show:2, state:4, access:9, area:5, "area-status":6, note:7, recovery:4 },
  evidence: { list:1, register:7, show:2, custody:4, transfer:5, accept:5, reject:4, condition:6, package:5, "forensic-submit":5, "forensic-return":6, quarantine:3 },
  forensics: { list:1, request:9, show:2, status:6, finding:7, report:3, addendum:4 },
  arrest: { list:1, consider:7, show:2, decide:5, execute:4, warrant:8, "warrant-show":2, "warrant-decide":4, "warrant-update":5, search:7, "search-show":2, "search-state":4, seizure:5 },
  custody: { list:1, intake:5, show:2, check:5, contact:4, release:4, transfer:5, resolve:7 },
  legal: { list:1, create:7, show:2, submit:3, decide:6, disclose:4, file:5 },
  court: { list:1, receive:4, show:2, hearing:4, hear:4, material:5, verdict:5, order:6 }
};

Object.assign(ACTION_COUNTS, {
  surveillance: { list:1, create:7, show:2, authorize:2, start:2, pause:2, resume:2, complete:2, cancel:2, source:7, "source-status":4, observe:7, link:3, summary:5, coverage:2 },
  training: { list:1, course:8, enrol:6, show:2, attendance:5, complete:4, assess:7, award:7, withdraw:4 },
  standards: { list:1, create:5, show:2, allegation:4, source:4, status:4, finding:7, outcome:5 },
  governance: { list:1, record:7, show:2, status:5 },
  corrections: { list:1, receive:8, show:2, admit:4, supervise:4, complete:4, release:5 },
  finance: { list:1, budget:7, "budget-show":2, commit:7, "commit-show":2, close:4, journal:7, "journal-show":2 },
  case: { show:2, assign:7 },
  mail: { inbox:1, sent:1, archived:1, notifications:1, directory:1, open:2, read:2, archive:2, send:4 },
  dispatch: { assign:2, arrive:2, begin:2, finish:2, clear:2, stand_down:2, available:2, issue:2, acknowledge:2, mobilise:2, start:2, complete:2, cancel:2, refuse:2, reassign:2 },
  chief: { status:1, accept:1, reject:1, selection:1, appoint:1, interview:8 },
  interview: { list:1, create:5, show:2, start:2, pause:2, resume:2, turn:5, "npc-turn":5, role:4, notice:6, derivative:6, translation:7, dispute:6, complete:2 },
  hr: { list:1, occupations:1, occupation:2, roster:3, leave:10, "leave-show":2, "cancel-leave":4, attendance:9, "attendance-show":2, "payroll-check":2 }
});
Object.freeze(ACTION_COUNTS);

function parsePythonInteger(value: string): bigint | null {
  const normalized = value.trim();
  if (!/^[+-]?\d(?:_?\d)*$/.test(normalized)) return null;
  try { return BigInt(normalized.replace(/_/g, "")); } catch { return null; }
}

function isJsonObject(value: string): boolean {
  try {
    const parsed: unknown = JSON.parse(value);
    return typeof parsed === "object" && parsed !== null && !Array.isArray(parsed);
  } catch {
    return false;
  }
}

function allowedValue(
  args: readonly string[], index: number, choices: readonly string[],
  message: string, suppliedToken: string
): PlayerCommandValidationResult | null {
  return choices.includes(args[index])
    ? null
    : validationFailure("invalid_value", message, suppliedToken);
}

function validateAdditionalCommand(
  token: string, args: readonly string[], suppliedToken: string
): PlayerCommandValidationResult | null {

  if (token === "academy") {
    const invalidAcademy = (message: string) => validationFailure("invalid_value", message, suppliedToken);
    const action = args[0] ?? "overview";
    const expected: Record<string, readonly [number, number]> = {
      overview:[0,0], "my-training":[0,0], instructor:[3,3], "graduation-summary":[1,1],
      schools:[0,0], school:[1,1], curriculum:[0,0], skills:[0,1], skill:[1,1],
      "skill-scenarios":[1,1], fitness:[0,0], "fitness-session":[3,3],
      "university-timetable":[0,0], governance:[0,0], courses:[0,1], course:[1,1],
      eligibility:[5,5], "qualification-action":[5,5], "handoff-show":[1,1],
      remedial:[4,4], appeal:[4,4], "appeal-decision":[4,4], enrol:[3,3],
      cadres:[0,0], staff:[0,1], timetable:[1,1], pathway:[2,2], "npc-cycle":[1,1],
      mandatory:[0,0], practicals:[0,1], exercise:[4,4], calendar:[1,1],
      obligations:[2,2], "obligation-show":[1,1], "obligation-book":[2,2],
      "obligation-result":[3,3], credit:[1,1], transcript:[1,1], notifications:[1,1],
      "honours-refer":[5,5], "honours-show":[1,1], "honours-assess":[5,5],
      "honours-issue":[4,4], "recruit-start":[2,2], "recruit-show":[1,1],
      "recruit-month":[2,2], "recruit-practical":[5,5], "recruit-graduate":[3,3]
    };
    const bounds=expected[action];
    if(!bounds) return invalidAcademy("Use academy my-training|instructor|schools|school|curriculum|courses|course|enrol|cadres|staff|timetable|pathway|npc-cycle|mandatory|practicals|exercise|obligations|credit|transcript|honours or recruit progression commands.");
    const supplied=args.length-1;
    if(supplied<bounds[0] || supplied>bounds[1]) return validationFailure("invalid_argument_count", "Incorrect argument count for academy "+action+".", suppliedToken);
    if(args.slice(1).some(v=>!v.trim())) return invalidAcademy("Academy command values cannot be blank.");
    const scores=Array.from({length:101},(_,n)=>String(n));
    if((action==="exercise"||action==="fitness-session") && !scores.includes(args[3])) return invalidAcademy("Exercise score must be a whole number from 0 to 100.");
    if(action==="recruit-practical" && !scores.includes(args[3])) return invalidAcademy("Practical score must be a whole number from 0 to 100.");
    if(action==="honours-assess" && (![2,3].every(i=>scores.includes(args[i])))) return invalidAcademy("Assessment scores must be whole numbers from 0 to 100.");
    if(action==="recruit-month" && !["1","2","3","4","5","6"].includes(args[2])) return invalidAcademy("Advance between 1 and 6 whole programme months.");
    if((action==="npc-cycle"||action==="calendar") && (!/^\d+$/.test(args[1]) || Number(args[1])<1)) return invalidAcademy(action==="npc-cycle"?"NPC cycle month must be a positive whole number.":"Academy calendar month must be a positive whole number.");
    if(action==="obligation-result" && !["PASS","FAIL","DEFERRED"].includes(args[3])) return invalidAcademy("Outcome must be PASS, FAIL or DEFERRED.");
    if(action==="honours-refer" && !["MERIT","DISTINGUISHED_SERVICE","BRAVERY","LIFESAVING","COMMENDATION","TEAMWORK"].includes(args[4])) return invalidAcademy("Unsupported honours award class.");
    return {ok:true,token,arguments:Object.freeze([...args])};
  }
  const counts = ACTION_COUNTS[token];
  if (!counts) return null;
  const action = args[0] ?? (token === "chief" ? "status" : token === "mail" ? "inbox" : "");
  if (token === "chief" && args.length === 0) return { ok: true, token, arguments: Object.freeze([]) };
  if (token === "dispatch" && args.length === 0) return { ok: true, token, arguments: Object.freeze([]) };
  if (token === "mail" && args.length === 0 && action === "inbox") return { ok: true, token, arguments: Object.freeze([]) };
  if (token === "mail" && action === "directory") {
    if (args.slice(1).join(" ").length > 80) return validationFailure("invalid_value", "Personnel directory search is limited to 80 characters.", suppliedToken);
    return { ok: true, token, arguments: Object.freeze([...args]) };
  }
  if (token === "dispatch") {
    const validActions = new Set(["assign","arrive","begin","finish","clear","stand_down","available","issue","acknowledge","mobilise","start","complete","cancel","refuse","reassign"]);
    if (args.length === 0) return { ok: true, token, arguments: Object.freeze([]) };
    if (args.length !== 2 || !validActions.has(action) || !args[1].trim()) return validationFailure("invalid_argument_count", "Use dispatch assign <incident-id> or dispatch issue|acknowledge|mobilise|start|complete|stand_down|cancel|refuse|reassign <deployment-id>.", suppliedToken);
    return { ok: true, token, arguments: Object.freeze([...args]) };
  }
  const count = counts[action];
  if (count === undefined) {
    const actions = Object.keys(counts).join("|");
    return validationFailure("invalid_value", `Use ${token} ${actions}.`, suppliedToken);
  }
  if (args.length !== count) {
    return validationFailure("invalid_argument_count", `Incorrect argument count for ${token} ${action}.`, suppliedToken);
  }
  const blank = (values: readonly string[]) => values.some(value => !value.trim());
  const invalid = (message: string) => validationFailure("invalid_value", message, suppliedToken);


  if (token === "interview") {
    if(blank(args.slice(1))) return invalid("Interview command values cannot be blank.");
    const rules:Record<string,{i:number;v:string[];m:string}>={
      "npc-turn":{i:3,v:["ANSWER","NON_ANSWER","VOLUNTEERED","CLARIFICATION"],m:"Unsupported NPC interview turn kind."},
      turn:{i:3,v:["QUESTION","ANSWER","NON_ANSWER","VOLUNTEERED","CLARIFICATION","NOTE","BREAK","INTERRUPTION"],m:"Unsupported interview turn kind."},
      role:{i:3,v:["INTERVIEWEE","INTERVIEWER","RECORDER","INTERPRETER","REPRESENTATIVE","SUPPORT","OBSERVER"],m:"Unsupported interview participant role."},
      notice:{i:3,v:["PREPARED","DELIVERED","ACKNOWLEDGED","DISPUTED"],m:"Unsupported interview notice status."},
      dispute:{i:4,v:["OPEN","RESOLVED","WITHDRAWN","REFUSED_TO_ADOPT"],m:"Unsupported interview dispute status."},
      derivative:{i:3,v:["TRANSCRIPT","SUMMARY","ADOPTED_STATEMENT"],m:"Use TRANSCRIPT, SUMMARY or ADOPTED_STATEMENT; use translation for translations."}
    };
    const rule=rules[action];if(rule){const e=allowedValue(args,rule.i,rule.v,rule.m,suppliedToken);if(e)return e;}
    const sourceIndex = action==="derivative" ? 4 : action==="translation" ? 3 : -1;
    if(sourceIndex!==-1 && args[sourceIndex].split(",").some(value=>!value.trim())) return invalid("Source turn IDs must be comma-separated non-empty IDs.");
    if(action==="translation" && (!args[4].trim() || !args[5].trim())) return invalid("Translation source and target languages are required.");
  } else if (token === "hr") {
    if(action==="occupations" && args.length===2) {
      if(!["GOV","HEA","EDU","MAR","TRA","CON","MFG","UTL","RET","PRO","TEC","FOD"].includes(args[1].toUpperCase())) return invalid("Unknown sector code. Use GOV HEA EDU MAR TRA CON MFG UTL RET PRO TEC or FOD.");
      return {ok:true,token,arguments:Object.freeze([...args])};
    }
    if(blank(args.slice(1))) return invalid("HR command values cannot be blank.");
    if(action==="roster"){const tick=parsePythonInteger(args[2]);if(tick===null||tick<0n)return invalid("Roster simulation tick must be a non-negative integer.");}
    if(action==="occupation" && !/^OCC-[A-Z]{3}-\d{3}$/.test(args[1])) return invalid("Use an exact occupation ID such as OCC-RET-001.");
    if(action==="leave"){
      if(!["annual","personal","training","public_service","other"].includes(args[3]) || !["APPROVED","DECLINED"].includes(args[4])) return invalid("Unsupported leave category or decision.");
      const start=parsePythonInteger(args[5]),end=parsePythonInteger(args[6]);if(start===null||end===null||start<0n||end<=start)return invalid("Leave ticks must form a valid non-negative interval.");
    }
    if(action==="attendance"){
      if(!["present","late","early_departure","absent","excused","unverified"].includes(args[4])) return invalid("Unsupported attendance status.");
      if(!["reported","verified","disputed","unverified"].includes(args[5])) return invalid("Unsupported attendance verification.");
      if((args[6]==="-") !== (args[7]==="-")) return invalid("Actual start and end ticks must both be supplied or both be -.");
      if(args[6]!=="-"){const start=parsePythonInteger(args[6]),end=parsePythonInteger(args[7]);if(start===null||end===null||start<0n||end<start)return invalid("Actual attendance ticks must be valid non-negative ticks.");}
    }
  } else if (token === "surveillance") {
    if (action === "source") {
      const e=allowedValue(args,3,["PHYSICAL","FIXED_SOURCE","MOBILE_SOURCE"],"Source type must be PHYSICAL, FIXED_SOURCE or MOBILE_SOURCE.",suppliedToken); if(e)return e;
    }
    if (action === "source-status") {
      const e=allowedValue(args,3,["AVAILABLE","DEGRADED","UNAVAILABLE","RETIRED"],"Unknown source status.",suppliedToken); if(e)return e;
    }
  } else if (token === "chief") {
    if (action === "interview") {
      if (!UUID_PATTERN.test(args[1])) return invalid("Interview personnel ID must be a UUID.");
      if (args.slice(2).some(v=>!/^[+-]?\d+$/.test(v) || Number(v)<0 || Number(v)>100)) return invalid("All six interview scores must be whole numbers from 0 to 100.");
    }
  } else if (token === "training") {
    if (blank(args.slice(1))) return invalid("Training command values cannot be blank.");
    if (action==="course" && ((args[5]==="-") !== (args[6]==="-"))) return invalid("Qualification reference and version must both be supplied or both be -.");
    if (action==="attendance") {const e=allowedValue(args,3,["ATTENDED","MISSED"],"Attendance must be ATTENDED or MISSED.",suppliedToken);if(e)return e;}
    if (action==="assess") {const e=allowedValue(args,3,["PASS","FAIL","DEFERRED"],"Assessment must be PASS, FAIL or DEFERRED.",suppliedToken);if(e)return e;}
    if (action==="award" && args[5]!=="-" && (parsePythonInteger(args[5])===null || parsePythonInteger(args[5])!<0n)) return invalid("Qualification expiry must be a non-negative tick or -.");
  } else if (token === "standards") {
    if (blank(args.slice(1))) return invalid("Professional-standards command values cannot be blank.");
    const rules:Record<string,{i:number;v:string[];m:string}>={create:{i:2,v:["COMPLAINT","INTERNAL_REFERRAL"],m:"Matter type must be COMPLAINT or INTERNAL_REFERRAL."},status:{i:2,v:["SCREENING","ACCEPTED","REFERRED","CLOSED","INVESTIGATING","REVIEW","DECIDED"],m:"Unsupported standards matter status."},finding:{i:3,v:["SUBSTANTIATED","NOT_SUBSTANTIATED","INCONCLUSIVE"],m:"Unsupported professional-standards finding."},outcome:{i:2,v:["NO_ACTION","GUIDANCE","REFERRAL_TO_DISCIPLINE","REMEDIAL_RECOMMENDATION"],m:"Unsupported professional-standards outcome."}};
    const rule=rules[action];if(rule){const e=allowedValue(args,rule.i,rule.v,rule.m,suppliedToken);if(e)return e;}
    if(action==="create" && blank(args[3].split(","))) return invalid("Subject references must be comma-separated and non-empty.");
    if(action==="finding" && blank(args[4].split(","))) return invalid("Finding source references must be comma-separated and non-empty.");
  } else if (token === "governance") {
    if(blank(args.slice(1))) return invalid("Governance command values cannot be blank.");
    const values=action==="record"?["APPROVED","APPROVED_WITH_CONDITIONS","REFUSED","DEFERRED"]:["APPROVED","APPROVED_WITH_CONDITIONS","REFUSED","DEFERRED","SUSPENDED","REVOKED"];
    if(action==="record"||action==="status"){const e=allowedValue(args,action==="record"?4:2,values,"Unsupported governance status.",suppliedToken);if(e)return e;}
  } else if (token === "corrections") {
    if(blank(args.slice(1))) return invalid("Corrections command values cannot be blank.");
    if(action==="receive"){
      const e=allowedValue(args,5,["CUSTODIAL","COMMUNITY"],"Sentence type must be CUSTODIAL or COMMUNITY.",suppliedToken);if(e)return e;
      if((args[5]==="CUSTODIAL") !== (args[6]!=="-")) return invalid("CUSTODIAL requires a facility reference; COMMUNITY must use -.");
    }
  } else if (token === "finance") {
    if(blank(args.slice(1))) return invalid("Finance command values cannot be blank.");
    if(action==="budget"){
      const amount=parsePythonInteger(args[3]),start=parsePythonInteger(args[5]),end=args[6]==="-"?null:parsePythonInteger(args[6]);
      if(amount===null||start===null||amount<0n||start<0n||(args[6]!=="-"&&(end===null||end<=start))) return invalid("Budget amount and effective ticks are invalid.");
    }
    if(action==="commit"){const amount=parsePythonInteger(args[3]);if(amount===null||amount<=0n)return invalid("Commitment amount must be a positive integer minor-unit value.");}
    if(action==="close"){const e=allowedValue(args,2,["SETTLED","CANCELLED"],"Commitment outcome must be SETTLED or CANCELLED.",suppliedToken);if(e)return e;}
    if(action==="journal"){
      for(const entry of args[5].split(",")){const p=entry.split(":");if(p.length!==3||!p[0].trim()||parsePythonInteger(p[1])===null||parsePythonInteger(p[2])===null||parsePythonInteger(p[1])!<0n||parsePythonInteger(p[2])!<0n) return invalid("Journal lines require an account and non-negative integer debit and credit values.");}
    }
  } else if (token === "case") {
    if(action==="assign" && (args.length!==7 || blank(args.slice(1)))) return validationFailure("invalid_argument_count", 'Use case assign <case-id> <expected-owner-ref|-> <new-owner-ref> "reason" <source-ref> <idempotency-key>.', suppliedToken);
    if(action==="assign" && args[2]===args[3]) return invalid("The new case owner must differ from the expected current owner.");
  } else if (token === "mail") {
    if(action==="directory") {
      if(args.slice(1).join(" ").length>80) return invalid("Personnel directory search is limited to 80 characters.");
      return {ok:true,token,arguments:Object.freeze([...args])};
    }
    if(action==="send" && (args.length!==4 || blank(args.slice(1)))) return validationFailure("invalid_argument_count", 'Use mail send <person-ref> "subject" "message".', suppliedToken);
    if(["open","read","archive"].includes(action) && !UUID_PATTERN.test(args[1])) return invalid("Message reference must be a UUID.");
  } else if (token === "dispatch") {
    if(args.length===0) return {ok:true,token,arguments:Object.freeze([])};
    const validActions=new Set(["assign","arrive","begin","finish","clear","stand_down","available","issue","acknowledge","mobilise","start","complete","cancel","refuse","reassign"]);
    if(args.length!==2 || !validActions.has(action) || !args[1].trim()) return validationFailure("invalid_argument_count", "Use dispatch assign <incident-id> or dispatch issue|acknowledge|mobilise|start|complete|stand_down|cancel|refuse|reassign <deployment-id>.", suppliedToken);
    return {ok:true,token,arguments:Object.freeze([...args])};
  }
  if (token === "investigation") {
    if (["create","show","report","lead","task","request","dispatch","progress"].includes(action)) {
      const ids = action === "show" ? args.slice(1,2) : args.slice(1,3);
      if (blank(ids)) return invalid("Investigation record IDs cannot be blank.");
    }
    if (action === "request") {
      if (!/^BP(?:1[7-9]|2[0-7])$/.test(args[3])) return invalid("Specialist owner must be BP17 through BP27.");
      if (blank(args.slice(4))) return invalid("Specialist request fields cannot be blank.");
    }
    if (action === "dispatch" && !isJsonObject(args[3])) return invalid("Specialist dispatch payload must be a JSON object.");
    if (action === "progress") {
      if (blank(args.slice(3,6))) return invalid("Owner workflow, operation and authority reference are required.");
      if (!isJsonObject(args[6])) return invalid("Owner progression fields must be a JSON object.");
    }
  } else if (token === "intelligence") {
    if (blank(args.slice(1))) return invalid("Intelligence command values cannot be blank.");
    if (action === "receive") {
      const e=allowedValue(args,5,["INTERNAL","RESTRICTED","COMPARTMENTED"],"Unknown intelligence handling restriction.",suppliedToken); if(e)return e;
    }
    if (action === "evaluate") {
      const e=allowedValue(args,3,["SOURCE_RELIABILITY","INFORMATION_CREDIBILITY"],"Evaluate source reliability and information credibility separately.",suppliedToken); if(e)return e;
    }
    if (action === "product") {
      const e=allowedValue(args,6,["LOW","MODERATE","HIGH","UNKNOWN"],"Unknown intelligence confidence grade.",suppliedToken); if(e)return e;
      if (parsePythonInteger(args[4])===null || parsePythonInteger(args[4])!<0n) return invalid("Cutoff tick must be a non-negative whole number.");
      if (blank(args[5].split(","))) return invalid("Product item references must be comma-separated non-empty IDs.");
    }
  } else if (token === "scene") {
    if (blank(args.slice(1))) return invalid("Scene command values cannot be blank.");
    const choices: Record<string,{index:number;values:string[];message:string}> = {
      state:{index:2,values:["PROPOSED","DESIGNATED","ASSESSED","CONTROLLED","EXAMINATION","SUSPENDED","RELEASED","REOPENED","CLOSED","CANCELLED"],message:"Unknown scene state."},
      access:{index:5,values:["ENTER","EXIT","DISCOVERED_LATER"],message:"Unknown scene access action."},
      "area-status":{index:3,values:["PLANNED","IN_PROGRESS","COMPLETED","PARTIAL","INACCESSIBLE","DEFERRED"],message:"Unknown search-area state."}
    };
    const rule=choices[action]; if(rule){const e=allowedValue(args,rule.index,rule.values,rule.message,suppliedToken);if(e)return e;}
  } else if (token === "evidence" || token === "forensics" || token === "arrest" || token === "custody" || token === "legal" || token === "court") {
    if (blank(args.slice(1))) return invalid(`${token[0].toUpperCase()}${token.slice(1)} command values cannot be blank.`);
    const rules: Record<string,Record<string,{index:number;values:string[];message:string}>> = {
      forensics:{
        status:{index:2,values:["ACCEPTED","IN_PROGRESS","PAUSED","COMPLETED","REVIEWED","REJECTED","CANCELLED"],message:"Unknown forensic examination status."},
        finding:{index:3,values:["OBSERVATION","RESULT","INTERPRETATION","LIMITATION"],message:"Unknown forensic finding kind."}
      },
      arrest:{
        decide:{index:2,values:["AUTHORISED","NOT_AUTHORISED","DEFERRED"],message:"Unknown arrest decision."},
        execute:{index:2,values:["COMPLETED","FAILED","CANCELLED"],message:"Unknown arrest execution outcome."},
        warrant:{index:4,values:["PERSON","PREMISES","VEHICLE","PROPERTY"],message:"Unknown warrant/search target kind."},
        search:{index:4,values:["PERSON","PREMISES","VEHICLE","PROPERTY"],message:"Unknown warrant/search target kind."},
        "warrant-decide":{index:2,values:["ISSUED","PARTIALLY_ISSUED","REFUSED"],message:"Unknown warrant decision."},
        "warrant-update":{index:2,values:["SUSPENDED","REVOKED","EXPIRED","EXECUTED","PARTIALLY_EXECUTED","UNSUCCESSFUL","ISSUED"],message:"Unknown warrant update."},
        "search-state":{index:2,values:["AUTHORISED","IN_PROGRESS","COMPLETED","PARTIAL","ABANDONED","CANCELLED"],message:"Unknown search state."}
      },
      custody:{
        check:{index:3,values:["COMPLETED","DECLINED"],message:"Welfare check must be COMPLETED or DECLINED."},
        resolve:{index:2,values:["ACCEPTED","REJECTED"],message:"Transfer outcome must be ACCEPTED or REJECTED."}
      },
      legal:{
        decide:{index:2,values:["CHARGE","NO_CHARGE","DEFER"],message:"Decision must be CHARGE, NO_CHARGE or DEFER."}
      },
      court:{
        hear:{index:2,values:["HELD","ADJOURNED","CANCELLED"],message:"Unsupported court outcome value."},
        material:{index:3,values:["RECEIVED","ADMITTED","LIMITED","EXCLUDED","DISPUTED"],message:"Unsupported court outcome value."},
        verdict:{index:2,values:["GUILTY","NOT_GUILTY","DISMISSED","UNRESOLVED"],message:"Unsupported court outcome value."},
        order:{index:3,values:["BAIL","REMAND","RELEASE","SENTENCE","OTHER"],message:"Unsupported court outcome value."}
      }
    };
    const rule=rules[token]?.[action]; if(rule){const e=allowedValue(args,rule.index,rule.values,rule.message,suppliedToken);if(e)return e;}
    if (token==="arrest" && ["warrant","search"].includes(action)) {
      const refs=args[action==="warrant"?5:6].split(",");
      if(blank(refs)) return invalid("Scope entries must be comma-separated non-empty references.");
    }
    if (token==="legal" && action==="create" && blank(args[5].split(","))) return invalid("Source references must be non-empty.");
    if (token==="legal" && action==="decide" && ((args[2]==="CHARGE") !== (args[4]!=="-"))) return invalid("Only CHARGE requires a charge reference; use - otherwise.");
    if (token==="court" && action==="order" && ((args[3]==="SENTENCE") !== (args[4]!=="-"))) return invalid("Only SENTENCE requires a sentence reference; use - otherwise.");
  }
  return {ok:true,token,arguments:Object.freeze([...args])};
}

export interface ParsedPlayerCommand {
  readonly token: string;
  readonly arguments: readonly string[];
  readonly originalText: string;
  readonly permissionAction: string;
  readonly classification: string;
  readonly confirmationRequired: boolean;
  readonly mayAdvanceTime: boolean;
}
export type PlayerCommandParseResult =
  | { readonly ok: true; readonly command: ParsedPlayerCommand }
  | { readonly ok: false; readonly error: PlayerCommandParseErrorCode };

/** Complete non-fuzzy parser boundary; dispatch and authorization remain separate. */
export function parsePlayerCommand(input: string): PlayerCommandParseResult {
  const lexed=lexPlayerCommand(input);
  if(!lexed.ok) return {ok:false,error:lexed.error};
  const {originalText,suppliedToken,normalizedToken,arguments:args}=lexed.value;
  const definition=PLAYER_COMMAND_BY_TOKEN.get(normalizedToken);
  if(!definition) return {ok:false,error:"unknown_command"};
  if(normalizedToken==="bingo"&&!isExactHiddenTruthRevealTrigger(originalText)) {
    return {ok:false,error:"unknown_command"};
  }
  const validated=validatePlayerCommandArguments(normalizedToken,args,suppliedToken);
  if(!validated.ok) return {ok:false,error:validated.error.code};
  return {
    ok:true,
    command:Object.freeze({
      token:definition.token,arguments:validated.arguments,originalText,
      permissionAction:definition.permissionAction,classification:definition.classification,
      confirmationRequired:definition.confirmationRequired,mayAdvanceTime:definition.mayAdvanceTime
    })
  };
}
