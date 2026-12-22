import { parsePlayerCommand } from "./player-command-parser.js";
import { renderCommandHelp } from "./player-command-help.js";
import { WorkspaceNavigation, renderHome, renderWorkspaceCatalogue } from "./player-workspace.js";
import type { PlayerCommandExecutor, PlayerCommandResult, Bp42CommandAuthorizer } from "./player-command-gateway.js";

export interface PlayerProfile {
  readonly playerId: string; readonly displayName: string; readonly officerPersonId: number | null;
  readonly careerId: string | null; readonly careerStage: "not_started" | "recruit" | "serving" | "former";
}
export type RuntimeLifecycle = "stopped" | "ready" | "running" | "paused" | "recovering" | "safe_halt";
export interface RuntimeStatus {
  readonly lifecycle: RuntimeLifecycle; readonly playerPresent: boolean; readonly worldTick: number;
  readonly calendarDay: number; readonly minuteOfDay: number;
}
export interface RuntimeKernelPort {
  status(): RuntimeStatus | Promise<RuntimeStatus>;
  transition(target: RuntimeLifecycle, playerPresent: boolean): RuntimeStatus | Promise<RuntimeStatus>;
}
export interface RecruitmentStatus {
  readonly intakeStatus: string; readonly requestedTick: number; readonly careerId: string | null;
  readonly careerStage?: string | null; readonly careerStatus?: string | null;
  readonly serviceNumber?: string | null; readonly serviceStanding?: string | null;
  readonly serviceStatus?: string | null; readonly supervisorPersonId?: number | null;
}
export interface ChiefRenewalPort {
  pendingOffer():{termId:string;dueTick:number;offerReason:string}|null|Promise<{termId:string;dueTick:number;offerReason:string}|null>;
  respond(decision:"accept"|"reject"):number|Promise<number>;
}
export interface RecruitmentPort {
  requestIntake(playerId: string, displayName: string, idempotencyKey: string): string | Promise<string>;
  status(playerId: string): readonly RecruitmentStatus[] | Promise<readonly RecruitmentStatus[]>;
}
export type PlayerDomainHandler = (args: readonly string[], context: PlayerCommandInterface) => PlayerCommandResult | Promise<PlayerCommandResult>;
const result=(ok:boolean,message:string,quitRequested=false):PlayerCommandResult=>Object.freeze({ok,message,...(quitRequested?{quitRequested:true}:{})});

/** Initial TypeScript port of the text-first player interface's core commands. */
export class PlayerCommandInterface implements PlayerCommandExecutor {
  workspaceNavigation=new WorkspaceNavigation();
  private bp42Authorizer:Bp42CommandAuthorizer|null=null;
  constructor(
    readonly kernel:RuntimeKernelPort,
    readonly profile:PlayerProfile,
    private readonly recruitment:RecruitmentPort|null=null,
    private readonly hiddenTruthRevealer:((playerId:string)=>string|Promise<string>)|null=null,
    private readonly domainHandlers:ReadonlyMap<string,PlayerDomainHandler>=new Map(),
    private readonly chiefRenewal:ChiefRenewalPort|null=null
  ) {
    if(!profile.playerId.trim()||!profile.displayName.trim()) throw new TypeError("player_id and display_name are required");
    if(!["not_started","recruit","serving","former"].includes(profile.careerStage)) throw new TypeError("unsupported career stage");
  }
  bindBp42Authorizer(authorizer:Bp42CommandAuthorizer):unknown {
    if(typeof authorizer!=="function") throw new TypeError("BP42 authorizer must be callable");
    const token=Object.freeze({previous:this.bp42Authorizer});this.bp42Authorizer=authorizer;return token;
  }
  resetBp42Authorizer(token:unknown):void {
    if(!token||typeof token!=="object"||!("previous" in token)) throw new TypeError("invalid BP42 authorizer token");
    this.bp42Authorizer=(token as {previous:Bp42CommandAuthorizer|null}).previous;
  }
  setBp42Authorizer(authorizer:Bp42CommandAuthorizer|null):void { this.bp42Authorizer=authorizer; }

  async execute(line:string):Promise<PlayerCommandResult> {
    const parsed=parsePlayerCommand(line);
    if(!parsed.ok) return parsed.error==="empty_input"?result(true,"Enter a command. Type help for the list."):result(false,"Invalid command.");
    const {token,arguments:args}=parsed.command;
    try {
      switch(token) {
        case "help": return result(true,renderCommandHelp().trimEnd());
        case "status": return await this.status();
        case "profile": return this.profileResult();
        case "recruit": return await this.recruit();
        case "career": return await this.career();
        case "chief": return await this.chief(args);
        case "start": return await this.start();
        case "pause": return await this.pause();
        case "resume": return await this.resume();
        case "quit": return await this.quit();
        case "home": return await this.home();
        case "workspaces": return result(true,renderWorkspaceCatalogue(this.workspaceNavigation.current));
        case "workspace": {
          this.workspaceNavigation=this.workspaceNavigation.select(args[0]);
          return result(true,`Current workspace: ${this.workspaceLabel()}`);
        }
        case "back":
          this.workspaceNavigation=this.workspaceNavigation.back();
          return result(true,`Current workspace: ${this.workspaceLabel()}`);
        case "where": return this.where();
        case "bingo": return await this.bingo();
        default: {
          const handler=this.domainHandlers.get(token);
          return handler?await handler(args,this):result(false,"Command unavailable.");
        }
      }
    } catch {
      return result(false,"Command unavailable.");
    }
  }

  private async status():Promise<PlayerCommandResult> {
    const s=await this.kernel.status();
    return result(true,[
      `Runtime: ${s.lifecycle}`,`Player present: ${s.playerPresent?"yes":"no"}`,
      `World tick: ${s.worldTick}`,`Calendar: day ${s.calendarDay}, minute ${s.minuteOfDay}`
    ].join("\n"));
  }
  private profileResult():PlayerCommandResult {
    const p=this.profile;
    return result(true,[
      `Player: ${p.displayName}`,`Player ID: ${p.playerId}`,`Career: ${p.careerStage}`,
      `Officer person ID: ${p.officerPersonId===null?"not assigned":p.officerPersonId}`,
      `Career ID: ${p.careerId??"not started"}`
    ].join("\n"));
  }
  private async recruit():Promise<PlayerCommandResult> {
    if(!this.recruitment) return result(false,"Recruitment service is not connected.");
    try {
      const intake=await this.recruitment.requestIntake(this.profile.playerId,this.profile.displayName,`recruit-request:${this.profile.playerId}`);
      return result(true,`Recruit intake ${intake} is pending. No police appointment or career is active yet.`);
    } catch { return result(false,"Recruit request unavailable."); }
  }
  private async career():Promise<PlayerCommandResult> {
    if(!this.recruitment) return result(false,"Recruitment service is not connected.");
    try {
      const records=await this.recruitment.status(this.profile.playerId);
      if(!records.length) return result(true,"No recruit intake or police career has been recorded.");
      const lines:string[]=[];
      for(const item of records) {
        lines.push(`Intake: ${item.intakeStatus} (requested tick ${item.requestedTick})`);
        if(item.careerId===null) lines.push("Career: not active; appointment outcome is pending");
        else lines.push(`Career: ${item.careerStage}/${item.careerStatus}; service ${item.serviceNumber}; standing ${item.serviceStanding}`);
      }
      return result(true,lines.join("\n"));
    } catch { return result(false,"Career status unavailable."); }
  }
  private async chief(args:readonly string[]):Promise<PlayerCommandResult> {
    const action=args[0]??"status";
    if(!["status","accept","reject"].includes(action)) {
      const handler=this.domainHandlers.get("chief");
      return handler?await handler(args,this):result(false,"Chief succession service is not connected.");
    }
    if(!this.chiefRenewal) return result(false,"Chief renewal service is not connected.");
    try {
      if(action==="status") {
        const offer=await this.chiefRenewal.pendingOffer();
        if(!offer) return result(true,"No Chief renewal offer is currently pending for your character.");
        return result(true,`Chief renewal offer for term ${offer.termId} is due at tick ${offer.dueTick}. You may respond with chief accept or chief reject.`);
      }
      const eventId=await this.chiefRenewal.respond(action as "accept"|"reject");
      if(action==="reject") return result(true,`Your Chief renewal offer was rejected. Event ${eventId} recorded. The succession cycle will open at the next term boundary.`);
      return result(true,`Your Chief renewal offer was accepted. Event ${eventId} recorded.`);
    } catch { return result(false,"Chief command unavailable. Check the current succession record before retrying."); }
  }
  private async start():Promise<PlayerCommandResult> {
    let s=await this.kernel.status();
    if(s.lifecycle==="paused") return result(false,"Simulation is paused. Use resume to continue.");
    if(s.lifecycle==="stopped") {
      await this.kernel.transition("ready",false);
      s=await this.kernel.status();
    }
    s=await this.kernel.transition("running",true);
    return result(true,`Active play started at world tick ${s.worldTick}.`);
  }
  private async pause():Promise<PlayerCommandResult> {
    await this.kernel.transition("paused",true);
    return result(true,"Simulation paused. World time is frozen.");
  }
  private async resume():Promise<PlayerCommandResult> {
    const s=await this.kernel.transition("running",true);
    return result(true,`Simulation resumed at world tick ${s.worldTick}.`);
  }
  private async quit():Promise<PlayerCommandResult> {
    const s=await this.kernel.status();
    if(s.lifecycle==="stopped") return result(true,"Game is already stopped.",true);
    await this.kernel.transition("stopped",false);
    return result(true,"Game closed. Player absent; world time is frozen.",true);
  }
  private async home():Promise<PlayerCommandResult> {
    const s=await this.kernel.status();
    return result(true,renderHome({
      playerId:this.profile.playerId,displayName:this.profile.displayName,careerStage:this.profile.careerStage
    },{lifecycle:{value:s.lifecycle},playerPresent:s.playerPresent,worldTick:s.worldTick},this.workspaceNavigation));
  }
  private where():PlayerCommandResult {
    const id=this.workspaceNavigation.current;
    const item=renderWorkspaceCatalogue(id).split("\n").find(line=>line.startsWith(">"));
    const label=item?.trim().split(/\s{2,}/)[1]?.split(" [")[0]??id;
    const workspaceAvailability=id==="home"||id==="system-status"?"available":"navigation_only";
    return result(true,`Workspace: ${label} (${id})\nSelected record: none\nCapability: ${workspaceAvailability}`);
  }
  private async bingo():Promise<PlayerCommandResult> {
    if(!this.hiddenTruthRevealer) return result(false,"Hidden-truth reveal service is not connected.");
    try {
      const value=await this.hiddenTruthRevealer(this.profile.playerId);
      if(typeof value!=="string"||!value.trim()) return result(false,"No revealable hidden truth is available.");
      return result(true,value);
    } catch { return result(false,"Hidden-truth reveal is unavailable."); }
  }
  private workspaceLabel():string {
    const lines=renderWorkspaceCatalogue(this.workspaceNavigation.current).split("\n");
    return lines.find(line=>line.startsWith(">"))?.trim().split(/\s{2,}/)[1]?.split(" [")[0]??this.workspaceNavigation.current;
  }

  async bp42Allowed(action:string,resource:string,purpose:string):Promise<boolean> {
    if(typeof this.bp42Authorizer!=="function") return false;
    try { return await this.bp42Authorizer(action,resource,purpose)===true; }
    catch { return false; }
  }
  async bp42Require(action:string,resource:string,purpose:string):Promise<void> {
    if(!await this.bp42Allowed(action,resource,purpose)) throw new Error("BP42 access denied.");
  }
  async bp42Sources(sourceRefs:readonly string[],purpose:string):Promise<void> {
    for(const source of new Set(sourceRefs)) {
      if(typeof source==="string"&&source.trim()) {
        const ref=source.trim();
        await this.bp42Require("read",ref.toLowerCase().startsWith("source:")?ref:`source:${ref}`,`${purpose}:source`);
      }
    }
  }
  async bp42Target(targetKind:string,targetRef:string,purpose:string):Promise<void> {
    const kind=targetKind.trim().toUpperCase();
    const resource=kind==="PERSON"?`person:${targetRef}`:`target:${kind.toLowerCase()}:${targetRef}`;
    await this.bp42Require("read",resource,`${purpose}:target`);
  }
  async bp42Exhibits(exhibitRefs:readonly string[],purpose:string):Promise<void> {
    for(const exhibit of new Set(exhibitRefs)) {
      if(typeof exhibit==="string"&&exhibit.trim()) {
        const ref=exhibit.trim();
        await this.bp42Require("read",`exhibit:${ref}`,`${purpose}:exhibit`);
        await this.bp42Require("read",`source:${ref}`,`${purpose}:source`);
      }
    }
  }
  async bp42FilterFields(values:Readonly<Record<string,unknown>>,action:string,resource:string,purpose:string):Promise<Record<string,unknown>> {
    const visible:Record<string,unknown>={};
    for(const [name,value] of Object.entries(values)) {
      if(await this.bp42Allowed(action,`${resource}/field/${name}`,purpose)) visible[name]=value;
    }
    return visible;
  }
  async bp05RequireSelectionRead():Promise<void> {
    await this.bp42Require("bp05.chief.selection.read","chief-selection:current","chief_succession");
  }
}
