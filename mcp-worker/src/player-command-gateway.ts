import { parsePlayerCommand } from "./player-command-parser.js";
import { PlayerAuthorizationService } from "./player-authorization.js";

export interface PlayerCommandResult { readonly ok: boolean; readonly message: string; }
export type Bp42CommandAuthorizer = (action: string, resource: string, purpose: string) => Promise<boolean>;
export interface PlayerCommandExecutor {
  readonly profile: { readonly playerId: string };
  execute(line: string): PlayerCommandResult | Promise<PlayerCommandResult>;
  bindBp42Authorizer?(authorizer: Bp42CommandAuthorizer): unknown;
  resetBp42Authorizer?(token: unknown): void;
  setBp42Authorizer?(authorizer: Bp42CommandAuthorizer | null): void;
}
const denied=():PlayerCommandResult=>Object.freeze({ok:false,message:"Access denied."});
const invalid=():PlayerCommandResult=>Object.freeze({ok:false,message:"Invalid command."});
const unavailable=():PlayerCommandResult=>Object.freeze({ok:false,message:"Command unavailable."});

/** TypeScript mirror of the Python AuthorizedPlayerCommandGateway. */
export class AuthorizedPlayerCommandGateway {
  readonly playerResource: string;
  constructor(
    readonly commands: PlayerCommandExecutor,
    readonly authorization: PlayerAuthorizationService,
    readonly principalId: string,
    readonly purpose = "gameplay"
  ) {
    if(!commands||typeof commands.execute!=="function"||!commands.profile?.playerId) throw new TypeError("commands must be a trusted player command executor");
    if(!principalId.trim()) throw new TypeError("principal id is required");
    this.playerResource=`player:${commands.profile.playerId}`;
  }

  async execute(credential: string, line: string): Promise<PlayerCommandResult> {
    if(typeof credential!=="string"||!credential) return denied();
    const parsed=parsePlayerCommand(line);
    if(!parsed.ok) return invalid();
    const command=parsed.command;
    const reveal=command.token==="bingo";
    const decision=await this.authorization.decide({
      credential,
      action:reveal?"reveal_hidden_truth":command.permissionAction,
      resource:this.playerResource,
      purpose:reveal?"player_requested_reveal":this.purpose,
      expectedPrincipalId:this.principalId,
      ...(reveal?{revealTrigger:command.originalText}:{})
    });
    if(!decision.allowed) return denied();

    if(!reveal&&(command.token==="find"||command.token==="inspect")) {
      const entityType=command.arguments[0];
      const action=`bp04.lookup.${command.token==="find"?"search":"inspect"}.${entityType}`;
      const resource=command.token==="find"?`bp04:${entityType}:search`:`bp04:${entityType}:${command.arguments[1]}`;
      const scoped=await this.authorization.decide({
        credential,action,resource,purpose:"player_property_lookup",
        expectedPrincipalId:this.principalId,expectedPrincipalKind:"player"
      });
      if(!scoped.allowed) return denied();
    }

    if(!reveal&&command.token==="case") {
      const [action,caseId]=command.arguments;
      if(action==="show"||action==="assign") {
        const scoped=await this.authorization.decide({
          credential,action:action==="show"?"bp15.case.read":"bp15.case.assign",
          resource:`case:${caseId}`,purpose:action==="show"?"case_view":"case_assignment",
          expectedPrincipalId:this.principalId,expectedPrincipalKind:"player"
        });
        if(!scoped.allowed) return denied();
      }
    }

    if(!reveal&&command.token==="chief") {
      const action=command.arguments[0]??"status";
      if(["status","accept","reject"].includes(action)) {
        const scoped=await this.authorization.decide({
          credential,action:action==="status"?"bp05.chief.renewal.read":"bp05.chief.renewal.respond",
          resource:`chief-renewal:player:${this.commands.profile.playerId}`,
          purpose:"chief_renewal_response",expectedPrincipalId:this.principalId,expectedPrincipalKind:"player"
        });
        if(!scoped.allowed) return denied();
      } else if(["selection","interview","appoint"].includes(action)) {
        const actionMap:Record<string,string>={selection:"bp05.chief.selection.open",interview:"bp05.chief.selection.assess",appoint:"bp05.chief.selection.appoint"};
        const purposeMap:Record<string,string>={selection:"chief_succession",interview:"chief_succession_assessment",appoint:"chief_succession_appointment"};
        const scoped=await this.authorization.decide({
          credential,action:actionMap[action],resource:"chief-selection:current",
          purpose:purposeMap[action],expectedPrincipalId:this.principalId,expectedPrincipalKind:"player"
        });
        if(!scoped.allowed) return denied();
        if(action==="interview") {
          const candidate=await this.authorization.decide({
            credential,action:"bp05.chief.selection.candidate.read",
            resource:`personnel:${command.arguments[1]}`,purpose:"chief_succession_assessment",
            expectedPrincipalId:this.principalId,expectedPrincipalKind:"player"
          });
          if(!candidate.allowed) return denied();
        }
      }
    }

    const bp42Authorize:Bp42CommandAuthorizer=async(action,resource,purpose)=>{
      const scoped=await this.authorization.decide({
        credential,action,resource,purpose,
        expectedPrincipalId:this.principalId,expectedPrincipalKind:"player"
      });
      return scoped.allowed;
    };
    let binding:unknown=null;
    const canBind=typeof this.commands.bindBp42Authorizer==="function"&&typeof this.commands.resetBp42Authorizer==="function";
    const canSet=typeof this.commands.setBp42Authorizer==="function";
    try {
      if(canBind) binding=this.commands.bindBp42Authorizer!(bp42Authorize);
      else if(canSet) this.commands.setBp42Authorizer!(bp42Authorize);
      return await this.commands.execute(line);
    } catch {
      return unavailable();
    } finally {
      if(canBind&&binding!==null) this.commands.resetBp42Authorizer!(binding);
      else if(canSet) this.commands.setBp42Authorizer!(null);
    }
  }
}
