export interface Workspace {
  readonly id: string; readonly label: string; readonly availability: "available" | "navigation_only";
}
export const WORKSPACES: readonly Workspace[] = Object.freeze([
  {id:"home",label:"Home / Shift Desk",availability:"available"},
  {id:"operations",label:"Operations",availability:"navigation_only"},
  {id:"cases",label:"Cases",availability:"navigation_only"},
  {id:"people",label:"People",availability:"navigation_only"},
  {id:"evidence-scenes",label:"Evidence / Scenes",availability:"navigation_only"},
  {id:"department",label:"Department",availability:"navigation_only"},
  {id:"legal-custody",label:"Legal / Custody",availability:"navigation_only"},
  {id:"resources-finance",label:"Resources / Finance",availability:"navigation_only"},
  {id:"reports-notifications",label:"Reports / Notifications",availability:"navigation_only"},
  {id:"system-status",label:"System Status",availability:"available"}
]);
export const WORKSPACE_BY_ID: ReadonlyMap<string,Workspace> = new Map(WORKSPACES.map(item=>[item.id,item]));
export const MAX_WORKSPACE_HISTORY=16;

export class WorkspaceNavigation {
  readonly current: string;
  readonly history: readonly string[];
  constructor(current="home",history:readonly string[] = []) {
    if(!WORKSPACE_BY_ID.has(current)) throw new Error("unknown workspace");
    if(history.length>MAX_WORKSPACE_HISTORY||history.some(id=>!WORKSPACE_BY_ID.has(id))) {
      throw new Error("invalid workspace history");
    }
    this.current=current;
    this.history=Object.freeze([...history]);
    Object.freeze(this);
  }
  select(workspaceId:string):WorkspaceNavigation {
    if(typeof workspaceId!=="string"||!WORKSPACE_BY_ID.has(workspaceId)) throw new Error("unknown workspace identifier");
    if(workspaceId===this.current) return this;
    return new WorkspaceNavigation(workspaceId,[...this.history,this.current].slice(-MAX_WORKSPACE_HISTORY));
  }
  back():WorkspaceNavigation {
    if(this.history.length===0) return this;
    return new WorkspaceNavigation(this.history[this.history.length-1],this.history.slice(0,-1));
  }
}
export function renderWorkspaceCatalogue(current:string):string {
  const active=WORKSPACE_BY_ID.get(current);
  if(!active) throw new Error("unknown workspace");
  return ["WORKSPACES",...WORKSPACES.map(item=>{
    const marker=item.id===current?">":" ";
    const availability=item.availability==="available"?"READY":"NOT CONNECTED — navigation only";
    return `${marker} ${item.id.padEnd(24," ")} ${item.label} [${availability}]`;
  })].join("\n");
}
export interface PlayerWorkspaceProfile {
  readonly playerId:string; readonly displayName:string; readonly careerStage:string;
}
export interface PlayerWorkspaceStatus {
  readonly lifecycle:{readonly value:string}; readonly playerPresent:boolean; readonly worldTick:number;
}
export function renderHome(profile:PlayerWorkspaceProfile,status:PlayerWorkspaceStatus,navigation:WorkspaceNavigation):string {
  const current=WORKSPACE_BY_ID.get(navigation.current);
  if(!current) throw new Error("unknown workspace");
  return [
    "SALTWATER — PLAYER WORKSPACE",
    `Player: ${profile.displayName}`,
    `Player ID: ${profile.playerId}`,
    `Career: ${profile.careerStage}`,
    `Runtime: ${status.lifecycle.value.toUpperCase()}`,
    `Player present: ${status.playerPresent?"yes":"no"}`,
    `World tick: ${status.worldTick}`,
    `Current workspace: ${current.label} (${current.id})`,
    `Workspace capability: ${current.availability==="available"?"available":"navigation only — domain service not connected"}`,
    "",
    renderWorkspaceCatalogue(navigation.current),
    "",
    "Commands: home | workspaces | workspace <id> | back | where",
    "Navigation is read-only. No simulation time advances from this screen."
  ].join("\n");
}
