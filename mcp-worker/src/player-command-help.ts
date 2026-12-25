import { PLAYER_COMMANDS } from "./player-commands.js";

const SUFFIX: Readonly<Record<string,string>> = Object.freeze({
  workspace:" <id>",
  find:" <type> <query>",
  inspect:" <type> <id>",
  navigate:' road "<atlas-road-name>" | <car|walk> <origin-node-or-access-point-id> <destination-node-or-access-point-id>',
  travel:" [start car|walk <origin> <destination> <journey-uuid>|continue <journey-uuid>|stop <journey-uuid>|status]",
  resources:" [readiness|inventory <unit-id>]",
  dispatch:" [assign <incident-id>]",
  investigation:" [list|create|show|lead|task|request|dispatch]",
  interview:" [list|create|show|start|pause|resume|turn|npc-turn|role|notice|derivative|translation|dispute|complete]",
  surveillance:" [list|create|show|authorize|start|pause|resume|complete|cancel|source|source-status|observe|link|summary|coverage]",
  intelligence:" [list|receive|show|evaluate|link|supersede|withdraw|product|disseminate]",
  scene:" [list|create|show|state|access|area|area-status|note|recovery]",
  evidence:" [list|register|show|custody|transfer|accept|reject|condition|package|forensic-submit|forensic-return|quarantine]",
  forensics:" [list|request|show|status|finding|report|addendum]",
  chief:" [status|accept|reject|selection|interview <personnel-id> <six scores>|appoint]",
  mail:' [directory [search]|inbox|sent|read <message-uuid>|archive <message-uuid>|send <person-ref> "subject" "message"]',
  case:' [show <case-id>|assign <case-id> <expected-owner-ref|-> <new-owner-ref> "reason" <source-ref> <idempotency-key>]',
  legal:" [list|create|show|submit|decide|disclose|file]",
  academy:" [schools|school|curriculum|courses|course|eligibility|enrol|qualification-action|handoff-show|remedial|appeal|appeal-decision|cadres|staff [post-or-npc-ref]|timetable|pathway|npc-cycle|mandatory|practicals|exercise|calendar|obligations|obligation-book|obligation-result|credit|transcript|notifications|honours-refer|honours-assess|honours-issue|recruit-start|recruit-show|recruit-month|recruit-practical|recruit-graduate]",
  court:" [list|create|show|hearing|hear|material|verdict|order]"
});

/** Ordinary help deliberately omits the hidden-truth reveal command. */
export function renderCommandHelp():string {
  const lines=["Saltwater commands"];
  for(const item of PLAYER_COMMANDS) {
    if(item.token==="bingo") continue;
    lines.push(`  ${item.token}${SUFFIX[item.token]??""}  ${item.purpose}`);
  }
  return lines.join("\n");
}
