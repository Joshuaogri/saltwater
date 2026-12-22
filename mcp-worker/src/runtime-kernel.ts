import type { SqlExecutor, SqlTransactionalExecutor } from "./player-postgres-security.js";

export type RuntimeLifecycle="stopped"|"ready"|"running"|"paused"|"recovering"|"safe_halt";
const LIFECYCLES:readonly RuntimeLifecycle[]=["stopped","ready","running","paused","recovering","safe_halt"];
const TRANSITIONS:Readonly<Record<RuntimeLifecycle,ReadonlySet<RuntimeLifecycle>>>={
  stopped:new Set(["ready"]),ready:new Set(["stopped","running","recovering"]),
  running:new Set(["stopped","paused","recovering"]),paused:new Set(["stopped","running","recovering"]),
  recovering:new Set(["ready","safe_halt"]),safe_halt:new Set(["recovering"])
};
const LIFECYCLE_EVENTS:Readonly<Record<string,string>>={
  "stopped>ready":"RUNTIME_READY","ready>running":"RUNTIME_START","paused>running":"RUNTIME_RESUME",
  "running>paused":"RUNTIME_PAUSE","running>stopped":"RUNTIME_STOP","ready>stopped":"RUNTIME_STOP",
  "paused>stopped":"RUNTIME_STOP","ready>recovering":"RUNTIME_RECOVERY","running>recovering":"RUNTIME_RECOVERY",
  "paused>recovering":"RUNTIME_RECOVERY","recovering>ready":"RUNTIME_RECOVERY",
  "recovering>safe_halt":"RUNTIME_RECOVERY","safe_halt>recovering":"RUNTIME_RECOVERY"
};
export class KernelError extends Error { constructor(message:string){super(message);this.name="KernelError";} }
export interface RuntimeState {
  readonly lifecycle:RuntimeLifecycle; readonly playerPresent:boolean; readonly bootstrapOpen:boolean;
  readonly worldTick:number; readonly calendarDay:number; readonly minuteOfDay:number;
  readonly lastEventId:number|null;
}
export interface RuntimeEvent {
  readonly eventId:number; readonly code:string; readonly worldTick:number; readonly occurredAtTick:number;
  readonly causationId:number|null; readonly correlationId:string|null; readonly idempotencyKey:string|null;
  readonly subjectKind:string|null; readonly subjectId:number|null; readonly sourceRef:string|null;
  readonly attributes:Readonly<Record<string,unknown>>;
}
export interface RuntimeStore {
  snapshot():Promise<RuntimeState>;
  closeBootstrap():Promise<RuntimeState>;
  transition(target:RuntimeLifecycle,playerPresent:boolean):Promise<RuntimeState>;
  appendEvent(event:RuntimeEvent):Promise<RuntimeEvent>;
  appendTick(event:RuntimeEvent):Promise<RuntimeState>;
}
type StateRow={state:number;player_present:boolean;bootstrap_open:boolean;world_tick:number;calendar_day:number;minute_of_day:number;last_event_id:number|null};
function lifecycleFromOrdinal(value:number):RuntimeLifecycle {
  const item=LIFECYCLES[value];if(!item)throw new KernelError("runtime lifecycle value is invalid");return item;
}
function stateFromRow(row:StateRow):RuntimeState {
  return Object.freeze({lifecycle:lifecycleFromOrdinal(row.state),playerPresent:row.player_present,
    bootstrapOpen:row.bootstrap_open,worldTick:Number(row.world_tick),calendarDay:Number(row.calendar_day),
    minuteOfDay:Number(row.minute_of_day),lastEventId:row.last_event_id===null?null:Number(row.last_event_id)});
}
function sortJson(value:unknown):unknown {
  if(Array.isArray(value)) return value.map(sortJson);
  if(value!==null&&typeof value==="object") {
    const source=value as Record<string,unknown>;
    return Object.fromEntries(Object.keys(source).sort().map(key=>[key,sortJson(source[key])]));
  }
  return value;
}
function stableJson(value:unknown):string { return JSON.stringify(sortJson(value))??"null"; }
function attributesObject(value:unknown):Record<string,unknown> {
  if(value===null||value===undefined)return {};
  if(typeof value==="string") {const parsed=JSON.parse(value);return parsed&&typeof parsed==="object"&&!Array.isArray(parsed)?parsed:{};}
  return typeof value==="object"&&!Array.isArray(value)?value as Record<string,unknown>:{};
}

/** PostgreSQL runtime store; every state mutation is transaction-scoped. */
export class PostgresRuntimeStore implements RuntimeStore {
  constructor(private readonly db:SqlTransactionalExecutor) {}
  private async state(tx:SqlExecutor):Promise<RuntimeState> {
    const r=await tx.query<StateRow>(`SELECT state,player_present,bootstrap_open,world_tick,calendar_day,minute_of_day,last_event_id FROM sw_runtime.state WHERE singleton=1`);
    if(!r.rows[0])throw new KernelError("runtime singleton is missing");
    return stateFromRow(r.rows[0]);
  }
  async snapshot():Promise<RuntimeState> { return this.state(this.db); }

  async closeBootstrap():Promise<RuntimeState> {
    return this.db.transaction(async tx=>{
      const r=await tx.query<{state:number;bootstrap_open:boolean;world_tick:number}>(`SELECT state,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1 FOR UPDATE`);
      const row=r.rows[0];if(!row)throw new KernelError("runtime singleton is missing");
      if(row.bootstrap_open) {
        if(row.state!==1||Number(row.world_tick)!==0)throw new KernelError("bootstrap can close only in ready state at world tick zero");
        await tx.query(`UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1`);
      }
      return this.state(tx);
    });
  }

  async transition(target:RuntimeLifecycle,playerPresent:boolean):Promise<RuntimeState> {
    return this.db.transaction(async tx=>{
      const r=await tx.query<{state:number;player_present:boolean;bootstrap_open:boolean;world_tick:number}>(`
        SELECT state,player_present,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1 FOR UPDATE
      `);
      const row=r.rows[0];if(!row)throw new KernelError("runtime singleton is missing");
      const old=lifecycleFromOrdinal(row.state);
      if(target===old) {
        if(playerPresent!==row.player_present)throw new KernelError("presence changes require a lifecycle transition");
        return this.state(tx);
      }
      if(!TRANSITIONS[old].has(target))throw new KernelError(`invalid lifecycle transition: ${old} -> ${target}`);
      if(target==="running"&&(row.bootstrap_open||!playerPresent))throw new KernelError("runtime requires closed bootstrap and a present player");
      if(target==="stopped"&&playerPresent)throw new KernelError("stopped runtime cannot have a present player");
      await tx.query(`UPDATE sw_runtime.state SET state=$1,player_present=$2 WHERE singleton=1`,[LIFECYCLES.indexOf(target),playerPresent]);
      const code=LIFECYCLE_EVENTS[`${old}>${target}`];
      if(code) {
        const eventId=await this.insertEvent(tx,code,Number(row.world_tick),null,null,null);
        await tx.query(`UPDATE sw_runtime.state SET last_event_id=$1 WHERE singleton=1`,[eventId]);
      }
      return this.state(tx);
    });
  }

  private async insertEvent(tx:SqlExecutor,code:string,tick:number,causationId:number|null,
    correlationId:string|null,idempotencyKey:string|null,extra: {
      subjectKind?:string|null;subjectId?:number|null;sourceRef?:string|null;attributes?:Readonly<Record<string,unknown>>;
    }={}):Promise<number> {
    const type=await tx.query<{event_type_id:number}>(`SELECT event_type_id FROM sw_core.event_type WHERE event_code=$1`,[code]);
    if(!type.rows[0])throw new KernelError(`unknown event code: ${code}`);
    let encoded:string;
    try {encoded=stableJson(extra.attributes??{});} catch {throw new KernelError("event attributes must contain JSON-compatible values");}
    const inserted=await tx.query<{event_id:number}>(`
      INSERT INTO sw_core.simulation_event
        (event_type_id,occurred_at,world_tick,causation_event_id,correlation_id,idempotency_key,
         subject_kind,subject_id,source_ref,attributes)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10::jsonb) RETURNING event_id
    `,[type.rows[0].event_type_id,new Date(),tick,causationId,correlationId,idempotencyKey,
      extra.subjectKind??null,extra.subjectId??null,extra.sourceRef??null,encoded]);
    if(!inserted.rows[0])throw new KernelError("runtime event insert did not return an event ID");
    return Number(inserted.rows[0].event_id);
  }

  async appendEvent(event:RuntimeEvent):Promise<RuntimeEvent> {
    return this.db.transaction(async tx=>{
      const state=await tx.query<{state:number;player_present:boolean;world_tick:number}>(`
        SELECT state,player_present,world_tick FROM sw_runtime.state WHERE singleton=1 FOR UPDATE
      `);
      const row=state.rows[0];if(!row)throw new KernelError("runtime singleton is missing");
      if(event.idempotencyKey) {
        const prior=await tx.query<{
          event_id:number;event_code:string;world_tick:number;causation_event_id:number|null;
          correlation_id:string|null;idempotency_key:string;subject_kind:string|null;subject_id:number|null;
          source_ref:string|null;attributes:unknown;
        }>(`
          SELECT e.event_id,t.event_code,e.world_tick,e.causation_event_id,e.correlation_id,e.idempotency_key,
                 e.subject_kind,e.subject_id,e.source_ref,e.attributes
          FROM sw_core.simulation_event e JOIN sw_core.event_type t USING(event_type_id)
          WHERE e.idempotency_key=$1
        `,[event.idempotencyKey]);
        const p=prior.rows[0];
        if(p) {
          const stored=attributesObject(p.attributes);
          if(p.event_code!==event.code||p.correlation_id!==event.correlationId||
             p.subject_kind!==event.subjectKind||p.subject_id!==event.subjectId||
             p.source_ref!==event.sourceRef||stableJson(stored)!==stableJson(event.attributes)) {
            throw new KernelError("idempotency key was already used for a different event payload");
          }
          return Object.freeze({...event,eventId:Number(p.event_id),worldTick:Number(p.world_tick),occurredAtTick:Number(p.world_tick),attributes:stored});
        }
      }
      if(row.state!==2||!row.player_present)throw new KernelError("world events require a running, player-present runtime");
      if(event.worldTick!==Number(row.world_tick))throw new KernelError("event tick must equal committed runtime tick");
      const eventId=await this.insertEvent(tx,event.code,Number(row.world_tick),event.causationId,
        event.correlationId,event.idempotencyKey,{subjectKind:event.subjectKind,subjectId:event.subjectId,
          sourceRef:event.sourceRef,attributes:event.attributes});
      await tx.query(`UPDATE sw_runtime.state SET last_event_id=$1 WHERE singleton=1`,[eventId]);
      return Object.freeze({...event,eventId});
    });
  }

  async appendTick(event:RuntimeEvent):Promise<RuntimeState> {
    return this.db.transaction(async tx=>{
      const state=await tx.query<{state:number;player_present:boolean;world_tick:number}>(`
        SELECT state,player_present,world_tick FROM sw_runtime.state WHERE singleton=1 FOR UPDATE
      `);
      const row=state.rows[0];if(!row)throw new KernelError("runtime singleton is missing");
      if(event.idempotencyKey) {
        const prior=await tx.query<{event_code:string;correlation_id:string|null;subject_kind:string|null;
          subject_id:number|null;source_ref:string|null;attributes:unknown}>(`
          SELECT t.event_code,e.correlation_id,e.subject_kind,e.subject_id,e.source_ref,e.attributes
          FROM sw_core.simulation_event e JOIN sw_core.event_type t USING(event_type_id)
          WHERE e.idempotency_key=$1
        `,[event.idempotencyKey]);
        const p=prior.rows[0];
        if(p) {
          if(p.event_code!=="CLOCK_ADVANCE"||p.correlation_id!==event.correlationId||
             p.subject_kind!==event.subjectKind||p.subject_id!==event.subjectId||
             p.source_ref!==event.sourceRef||stableJson(attributesObject(p.attributes))!==stableJson(event.attributes)) {
            throw new KernelError("idempotency key was already used for a different event payload");
          }
          return this.state(tx);
        }
      }
      if(row.state!==2||!row.player_present)throw new KernelError("world time is frozen unless player is present and runtime is running");
      const nextTick=Number(row.world_tick)+1;
      if(event.worldTick!==nextTick)throw new KernelError("tick must advance exactly once");
      await tx.query(`UPDATE sw_runtime.state SET world_tick=$1 WHERE singleton=1`,[nextTick]);
      const eventId=await this.insertEvent(tx,"CLOCK_ADVANCE",nextTick,null,event.correlationId,event.idempotencyKey,
        {subjectKind:event.subjectKind,subjectId:event.subjectId,sourceRef:event.sourceRef,attributes:event.attributes});
      await tx.query(`UPDATE sw_runtime.state SET last_event_id=$1 WHERE singleton=1`,[eventId]);
      const movement=event.attributes.bp03_movement;
      if(movement!==undefined&&movement!==null) await this.recordMovement(tx,event,nextTick,movement);
      return this.state(tx);
    });
  }

  private async recordMovement(tx:SqlExecutor,event:RuntimeEvent,nextTick:number,value:unknown):Promise<void> {
    if(event.subjectKind!=="person"||!Number.isInteger(event.subjectId)||event.subjectId===null||event.subjectId<1) {
      throw new KernelError("BP03 movement requires the authenticated canonical person subject");
    }
    if(value===null||typeof value!=="object"||Array.isArray(value))throw new KernelError("BP03 movement metadata must be an object");
    const movement=value as Record<string,unknown>;
    const required=["from_location_ref","to_location_ref","movement_kind","travel_mode","confidence","occurred_tick","source_ref","actor_ref","reason"];
    if(Object.keys(movement).sort().join("|")!==required.slice().sort().join("|"))throw new KernelError("BP03 movement metadata is incomplete or contains unsupported fields");
    for(const key of ["from_location_ref","to_location_ref","source_ref","actor_ref","reason"]) {
      const item=movement[key],limit=key==="actor_ref"?120:key==="reason"?240:200;
      if(typeof item!=="string"||!item.trim()||item.length>limit)throw new KernelError(`BP03 movement ${key} is invalid`);
    }
    if(movement.from_location_ref===movement.to_location_ref)throw new KernelError("BP03 movement must connect two different road junctions");
    if(movement.movement_kind!=="estimated")throw new KernelError("player road travel must be recorded as an estimated movement");
    if(movement.travel_mode!=="walking"&&movement.travel_mode!=="driving")throw new KernelError("player road travel mode is unsupported");
    if(typeof movement.confidence!=="number"||!Number.isFinite(movement.confidence)||movement.confidence<0||movement.confidence>1)throw new KernelError("BP03 movement confidence must be between zero and one");
    if(!Number.isInteger(movement.occurred_tick)||movement.occurred_tick!==nextTick)throw new KernelError("BP03 movement must be recorded at the exact clock tick being committed");
    if(typeof movement.source_ref!=="string"||!movement.source_ref.startsWith("player-road-step:")||movement.source_ref!==event.idempotencyKey)throw new KernelError("BP03 movement source reference must match the player road step idempotency key");
    if(typeof movement.actor_ref!=="string"||!movement.actor_ref.startsWith("player:"))throw new KernelError("BP03 movement actor must be the authenticated player");
    await tx.query(`SELECT sw_people.record_person_movement($1::integer,$2::text,$3::text,$4::text,$5::text,$6::numeric,$7::bigint,$8::text,$9::text,$10::text)`,
      [event.subjectId,movement.from_location_ref,movement.to_location_ref,movement.movement_kind,movement.travel_mode,
       movement.confidence,movement.occurred_tick,movement.source_ref,movement.actor_ref,movement.reason]);
    const found=await tx.query<{event_id:number}>(`SELECT event_id FROM sw_people.person_movement_event WHERE person_id=$1 AND source_ref=$2`,
      [event.subjectId,movement.source_ref]);
    if(!found.rows[0])throw new KernelError("BP03 movement record could not be verified");
    await tx.query(`UPDATE sw_runtime.state SET last_event_id=$1 WHERE singleton=1`,[Number(found.rows[0].event_id)]);
  }
}

/** Kernel façade keeps world-state changes inside the configured durable store. */
export class RuntimeKernel {
  constructor(private readonly store:RuntimeStore) {}
  status():Promise<RuntimeState> { return this.store.snapshot(); }
  closeBootstrap():Promise<RuntimeState> { return this.store.closeBootstrap(); }
  transition(target:RuntimeLifecycle,playerPresent=false):Promise<RuntimeState> {
    return this.store.transition(target,playerPresent);
  }
  async record(code:string,options: {
    idempotencyKey?:string|null;causationId?:number|null;correlationId?:string|null;
    subjectKind?:string|null;subjectId?:number|null;sourceRef?:string|null;
    attributes?:Readonly<Record<string,unknown>>;
  }={}):Promise<RuntimeEvent> {
    const state=await this.store.snapshot();
    const event:RuntimeEvent={eventId:0,code,worldTick:state.worldTick,occurredAtTick:state.worldTick,
      causationId:options.causationId??null,correlationId:options.correlationId??null,
      idempotencyKey:options.idempotencyKey??null,subjectKind:options.subjectKind??null,
      subjectId:options.subjectId??null,sourceRef:options.sourceRef??null,attributes:options.attributes??{}};
    return this.store.appendEvent(event);
  }
  async advanceTick(options: {
    idempotencyKey?:string|null;correlationId?:string|null;subjectKind?:string|null;
    subjectId?:number|null;sourceRef?:string|null;attributes?:Readonly<Record<string,unknown>>;
  }={}):Promise<RuntimeState> {
    const state=await this.store.snapshot();const next=state.worldTick+1;
    const event:RuntimeEvent={eventId:0,code:"CLOCK_ADVANCE",worldTick:next,occurredAtTick:next,
      causationId:null,correlationId:options.correlationId??null,idempotencyKey:options.idempotencyKey??null,
      subjectKind:options.subjectKind??null,subjectId:options.subjectId??null,
      sourceRef:options.sourceRef??null,attributes:options.attributes??{}};
    return this.store.appendTick(event);
  }
}
