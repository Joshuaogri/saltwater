import test from "node:test";
import assert from "node:assert/strict";
import {
  tokenizePlayerCommand, isExactHiddenTruthRevealTrigger, lexPlayerCommand, parsePlayerCommand,
  hasCanonicalPlayerCommandForm, validatePlayerCommandArguments
} from "../.test-build/player-command-parser.js";
import { PlayerAuthorizationService } from "../.test-build/player-authorization.js";
import { PostgresPlayerSessionVerifier, PostgresPlayerAuditSink, PostgresPlayerGrantProvider } from "../.test-build/player-postgres-security.js";
import { PostgresPlayerContextResolver, PlayerContextError } from "../.test-build/player-context.js";
import { AuthorizedPlayerCommandGateway } from "../.test-build/player-command-gateway.js";
import { PlayerCommandRuntime } from "../.test-build/player-command-runtime.js";
import { WorkspaceNavigation, renderWorkspaceCatalogue, renderHome } from "../.test-build/player-workspace.js";
import { renderCommandHelp } from "../.test-build/player-command-help.js";
import { PlayerCommandInterface } from "../.test-build/player-command-interface.js";
import { RuntimeKernel, PostgresRuntimeStore, KernelError } from "../.test-build/runtime-kernel.js";
import { HyperdriveSqlExecutor } from "../.test-build/hyperdrive-database.js";
import { PostgresRecruitmentService, RecruitmentError } from "../.test-build/player-recruitment.js";
import { PostgresPlayerChiefRenewalService, ChiefRenewalDecisionError } from "../.test-build/player-chief-renewal.js";
import { FOUNDATIONAL_CANON, validateFoundationalCanon } from "../.test-build/player-foundations.js";
import { PostgresPlayerActivationService, PlayerActivationError } from "../.test-build/player-activation.js";
import { createPostgresPlayerRuntime } from "../.test-build/postgres-player-runtime.js";
import { PostgresPlayerApplicationFactory, REQUIRED_PLAYER_DOMAIN_TOKENS, IncompletePlayerApplicationError } from "../.test-build/player-application-factory.js";
import { selectChief, ChiefSelectionError, INTERVIEW_METRICS } from "../.test-build/chief-selection.js";
import { PostgresChiefSelectionCycleService, ChiefSelectionCycleError, createChiefSelectionDomainHandler } from "../.test-build/chief-selection-cycle.js";

test("quoted arguments and empty strings are preserved", () => {
  assert.deepEqual(tokenizePlayerCommand('find property "Civic Terrace 12"'), {ok:true,tokens:["find","property","Civic Terrace 12"]});
  assert.deepEqual(tokenizePlayerCommand('mail send NPC-1 "" "hello world"'), {ok:true,tokens:["mail","send","NPC-1","","hello world"]});
});
test("malformed quotes and trailing escapes are rejected", () => {
  assert.deepEqual(tokenizePlayerCommand('find property "unfinished'), {ok:false,error:"malformed_syntax"});
  assert.deepEqual(tokenizePlayerCommand("find property trailing\\"), {ok:false,error:"malformed_syntax"});
});
test("lexing normalizes the token without altering arguments", () => {
  const result=lexPlayerCommand('FIND property "Civic Terrace"');
  assert.equal(result.ok,true);
  if(result.ok){assert.equal(result.value.normalizedToken,"find");assert.deepEqual(result.value.arguments,["property","Civic Terrace"]);}
});
test("canonical spacing accepts one separator only", () => {
  assert.equal(hasCanonicalPlayerCommandForm("find property Civic",["find","property","Civic"]),true);
  assert.equal(hasCanonicalPlayerCommandForm("find  property Civic",["find","property","Civic"]),false);
  assert.equal(hasCanonicalPlayerCommandForm(" find property Civic",["find","property","Civic"]),false);
});
test("hidden truth requires exact standalone lowercase bingo", () => {
  for(const value of ["bingo","BINGO"," bingo","bingo ","bingo now","bingo\nbingo"]) assert.equal(isExactHiddenTruthRevealTrigger(value),value==="bingo");
});
test("workspace, find and inspect validators enforce canonical values", () => {
  assert.equal(validatePlayerCommandArguments("workspace",["operations"]).ok,true);
  assert.equal(validatePlayerCommandArguments("workspace",["not-a-workspace"]).ok,false);
  assert.equal(validatePlayerCommandArguments("find",["property","12 Civic"]).ok,true);
  assert.equal(validatePlayerCommandArguments("find",["property","x"]).ok,false);
  assert.equal(validatePlayerCommandArguments("inspect",["unit","UNIT-001"]).ok,true);
  assert.equal(validatePlayerCommandArguments("inspect",["unknown","UNIT-001"]).ok,false);
});
test("travel validates UUIDs and supported modes", () => {
  const id="123e4567-e89b-12d3-a456-426614174000";
  assert.equal(validatePlayerCommandArguments("travel",["start","car","A","B",id]).ok,true);
  assert.equal(validatePlayerCommandArguments("travel",["start","plane","A","B",id]).ok,false);
  assert.equal(validatePlayerCommandArguments("travel",["continue",id]).ok,true);
  assert.equal(validatePlayerCommandArguments("travel",["continue","not-a-uuid"]).ok,false);
});

test("reference parity: Chief interview accepts Python-compatible signed integer scores", () => {
  const id="123e4567-e89b-12d3-a456-426614174000";
  assert.equal(validatePlayerCommandArguments("chief",["interview",id,"+1","-0","01","0","99","100"]).ok,true);
  assert.equal(validatePlayerCommandArguments("chief",["interview",id,"+101","0","0","0","0","0"]).ok,false);
  assert.equal(validatePlayerCommandArguments("chief",["interview",id,"1.0","0","0","0","0","0"]).ok,false);
});

test("reference parity: Academy month and score boundaries", () => {
  assert.equal(validatePlayerCommandArguments("academy",["npc-cycle","2"]).ok,true);
  assert.equal(validatePlayerCommandArguments("academy",["npc-cycle","month-two"]).ok,false);
  assert.equal(validatePlayerCommandArguments("academy",["calendar","12"]).ok,true);
  assert.equal(validatePlayerCommandArguments("academy",["calendar","0"]).ok,false);
  assert.equal(validatePlayerCommandArguments("academy",["exercise","RANGE","EX-1","100","notes"]).ok,true);
  assert.equal(validatePlayerCommandArguments("academy",["fitness-session","P-1","FIT-1","101"]).ok,false);
});
test("reference parity: flexible mail directory and nonblank send fields", () => {
  assert.equal(validatePlayerCommandArguments("mail",["directory","officer","smith"]).ok,true);
  assert.equal(validatePlayerCommandArguments("mail",["directory","x".repeat(81)]).ok,false);
  assert.equal(validatePlayerCommandArguments("mail",["send","P-1","","message"]).ok,false);
  assert.equal(validatePlayerCommandArguments("mail",["send","P-1","Subject","Message"]).ok,true);
});
test("reference parity: dispatch validates action, ID and blank values", () => {
  assert.equal(validatePlayerCommandArguments("dispatch",[]).ok,true);
  assert.equal(validatePlayerCommandArguments("dispatch",["assign","INC-1"]).ok,true);
  assert.equal(validatePlayerCommandArguments("dispatch",["assign",""]).ok,false);
  assert.equal(validatePlayerCommandArguments("dispatch",["unknown","ID"]).ok,false);
  assert.equal(validatePlayerCommandArguments("dispatch",["assign","ID","extra"]).ok,false);
});
test("reference parity: case assignment requires all fields", () => {
  assert.equal(validatePlayerCommandArguments("case",["show","CASE-1"]).ok,true);
  assert.equal(validatePlayerCommandArguments("case",["assign","CASE-1","-","OWNER-2","reason","SRC-1","KEY-1"]).ok,true);
  assert.equal(validatePlayerCommandArguments("case",["assign","CASE-1","","OWNER-2","reason","SRC-1","KEY-1"]).ok,false);
});

test("reference parity: interview derivative and translation fields", () => {
  assert.equal(validatePlayerCommandArguments("interview",["derivative","INT-1","DER-1","TRANSCRIPT","TURN-1,TURN-2","summary"]).ok,true);
  assert.equal(validatePlayerCommandArguments("interview",["derivative","INT-1","DER-1","UNKNOWN","TURN-1","summary"]).ok,false);
  assert.equal(validatePlayerCommandArguments("interview",["derivative","INT-1","DER-1","SUMMARY","TURN-1,,TURN-2","summary"]).ok,false);
  assert.equal(validatePlayerCommandArguments("interview",["translation","INT-1","TR-1","TURN-1,TURN-2","English","French","translation-ref"]).ok,true);
  assert.equal(validatePlayerCommandArguments("interview",["translation","INT-1","TR-1","TURN-1,,TURN-2","English","French","translation-ref"]).ok,false);
  assert.equal(validatePlayerCommandArguments("interview",["translation","INT-1","TR-1","TURN-1","English","","translation-ref"]).ok,false);
});

test("reference parity: finance and HR integer fields follow Python int semantics", () => {
  assert.equal(validatePlayerCommandArguments("finance",["commit","COM-1","BUD-1","+1","NGN","SRC-1","AUTH-1"]).ok,true);
  assert.equal(validatePlayerCommandArguments("finance",["commit","COM-1","BUD-1","1.0","NGN","SRC-1","AUTH-1"]).ok,false);
  assert.equal(validatePlayerCommandArguments("finance",["budget","B-1","NGN","+0","AUTH-1","+2","-"]).ok,true);
  assert.equal(validatePlayerCommandArguments("finance",["budget","B-1","NGN","1.0","AUTH-1","2","-"]).ok,false);
  assert.equal(validatePlayerCommandArguments("finance",["journal","J-1","NGN","SRC-1","AUTH-1","ACC:+0:-0","reason"]).ok,true);
  assert.equal(validatePlayerCommandArguments("hr",["roster","EMP-1","+0"]).ok,true);
  assert.equal(validatePlayerCommandArguments("hr",["leave","L-1","EMP-1","annual","APPROVED","+1","+2","AUTH-1","POL-1","reason"]).ok,true);
});

test("reference parity: evidence, forensics and arrest validation", () => {
  assert.equal(validatePlayerCommandArguments("evidence",["register","EX-1","BIOLOGICAL","SRC-1","SCENE-1","CASE-1","sealed swab"]).ok,true);
  assert.equal(validatePlayerCommandArguments("evidence",["register","EX-1","","SRC-1","-","-","description"]).ok,false);
  assert.equal(validatePlayerCommandArguments("forensics",["status","FX-1","COMPLETED","P-1","METHOD-1","reviewed"]).ok,true);
  assert.equal(validatePlayerCommandArguments("forensics",["status","FX-1","UNKNOWN","P-1","METHOD-1","reviewed"]).ok,false);
  assert.equal(validatePlayerCommandArguments("arrest",["decide","AR-1","AUTHORISED","DEC-1","lawful grounds"]).ok,true);
  assert.equal(validatePlayerCommandArguments("arrest",["decide","AR-1","MAYBE","DEC-1","reason"]).ok,false);
  assert.equal(validatePlayerCommandArguments("arrest",["warrant","W-1","CASE-1","PERSON-1","PERSON","SCOPE-1,,SCOPE-2","AUTH-1","EXP-1"]).ok,false);
});

test("reference parity: custody, legal and court decision constraints", () => {
  assert.equal(validatePlayerCommandArguments("custody",["check","C-1","CHK-1","COMPLETED","welfare check"]).ok,true);
  assert.equal(validatePlayerCommandArguments("custody",["check","C-1","CHK-1","MISSED","welfare check"]).ok,false);
  assert.equal(validatePlayerCommandArguments("legal",["decide","LR-1","CHARGE","DEC-1","CHG-1","charge supported"]).ok,true);
  assert.equal(validatePlayerCommandArguments("legal",["decide","LR-1","CHARGE","DEC-1","-","charge supported"]).ok,false);
  assert.equal(validatePlayerCommandArguments("court",["order","PR-1","ORD-1","SENTENCE","SENT-1","reason"]).ok,true);
  assert.equal(validatePlayerCommandArguments("court",["order","PR-1","ORD-1","SENTENCE","-","reason"]).ok,false);
  assert.equal(validatePlayerCommandArguments("court",["verdict","PR-1","GUILTY","DEC-1","reason"]).ok,true);
  assert.equal(validatePlayerCommandArguments("court",["verdict","PR-1","MAYBE","DEC-1","reason"]).ok,false);
});

test("reference parity: Python integer whitespace and underscore forms", () => {
  assert.equal(validatePlayerCommandArguments("finance",["commit","COM-2","B-1","  +1_000  ","NGN","SRC-1","AUTH-1"]).ok,true);
  assert.equal(validatePlayerCommandArguments("finance",["commit","COM-3","B-1","1__0","NGN","SRC-1","AUTH-1"]).ok,false);
  assert.equal(validatePlayerCommandArguments("hr",["roster","EMP-2"," 0_1 "]).ok,true);
  assert.equal(validatePlayerCommandArguments("hr",["roster","EMP-2","_10"]).ok,false);
});
test("reference parity: Academy honours referral award classes", () => {
  assert.equal(validatePlayerCommandArguments("academy",["honours-refer","REF-1","OP-1","P-1","BRAVERY","reason"]).ok,true);
  assert.equal(validatePlayerCommandArguments("academy",["honours-refer","REF-1","OP-1","P-1","UNKNOWN","reason"]).ok,false);
});

test("reference parity: training expiry and intelligence cutoff use Python integers", () => {
  assert.equal(validatePlayerCommandArguments("training",["award","REC-1","AWD-1","AUTH-1","ISS-1"," 1_000 ","reason"]).ok,true);
  assert.equal(validatePlayerCommandArguments("training",["award","REC-1","AWD-1","AUTH-1","ISS-1","-1","reason"]).ok,false);
  assert.equal(validatePlayerCommandArguments("intelligence",["product","PROD-1","title","scope"," 1_000 ","ITEM-1","HIGH","explain","caveat","gaps","limits"]).ok,true);
  assert.equal(validatePlayerCommandArguments("intelligence",["product","PROD-1","title","scope","-1","ITEM-1","HIGH","explain","caveat","gaps","limits"]).ok,false);
});

test("reference parity: surveillance source type and availability enums", () => {
  assert.equal(validatePlayerCommandArguments("surveillance",["source","OP-1","SRC-1","PHYSICAL","LOC-1","description","limits"]).ok,true);
  assert.equal(validatePlayerCommandArguments("surveillance",["source","OP-1","SRC-1","UNKNOWN","LOC-1","description","limits"]).ok,false);
  assert.equal(validatePlayerCommandArguments("surveillance",["source-status","OP-1","SRC-1","DEGRADED"]).ok,true);
  assert.equal(validatePlayerCommandArguments("surveillance",["source-status","OP-1","SRC-1","ONLINE"]).ok,false);
});
test("reference parity: standards matter, status, finding and outcome enums", () => {
  assert.equal(validatePlayerCommandArguments("standards",["create","MAT-1","COMPLAINT","NPC-1,NPC-2","reason"]).ok,true);
  assert.equal(validatePlayerCommandArguments("standards",["create","MAT-1","UNKNOWN","NPC-1","reason"]).ok,false);
  assert.equal(validatePlayerCommandArguments("standards",["finding","MAT-1","ALG-1","INCONCLUSIVE","SRC-1","rationale","reason"]).ok,true);
  assert.equal(validatePlayerCommandArguments("standards",["outcome","MAT-1","NO_ACTION","AUTH-1","reason"]).ok,true);
});
test("reference parity: governance decisions and corrections sentence routing", () => {
  assert.equal(validatePlayerCommandArguments("governance",["record","DEC-1","POLICY","SCOPE-1","APPROVED_WITH_CONDITIONS","AUTH-1","reason"]).ok,true);
  assert.equal(validatePlayerCommandArguments("governance",["record","DEC-1","POLICY","SCOPE-1","MAYBE","AUTH-1","reason"]).ok,false);
  assert.equal(validatePlayerCommandArguments("corrections",["receive","EX-1","PROC-1","PERSON-1","SENT-1","CUSTODIAL","FAC-1","reason"]).ok,true);
  assert.equal(validatePlayerCommandArguments("corrections",["receive","EX-1","PROC-1","PERSON-1","SENT-1","COMMUNITY","FAC-1","reason"]).ok,false);
});

function authFixture({grants=[],principalKind="player",principalStatus="active",sessionStatus="active",strength="standard",auditFails=false}={}) {
  const session={sessionId:"session-1",principalId:"principal-1",principalKind,principalStatus,sessionStatus,
    issuedAt:new Date("2026-01-01T00:00:00Z"),expiresAt:new Date("2027-01-01T00:00:00Z"),
    roles:new Set(["dispatcher"]),activePersonId:12,authenticationStrength:strength,policyVersion:"bp42-v1"};
  const records=[];
  const service=new PlayerAuthorizationService(
    {verify:credential=>credential==="valid"?session:null},
    {append:record=>{if(auditFails)throw new Error("audit unavailable");records.push(record);}},
    grants,"policy-v1",new Set(["sensitive.read"])
  );
  return {service,records};
}
test("BP42 authorization defaults to deny and honours explicit grants", async () => {
  const {service,records}=authFixture({grants:[{action:"case.read",resourcePattern:"case/*",purpose:"casework",effect:"allow",role:"dispatcher"}]});
  const allowed=await service.decide({credential:"valid",action:"case.read",resource:"case/42",purpose:"casework"});
  assert.equal(allowed.allowed,true);
  assert.equal(allowed.reason,"explicit_allow");
  assert.equal(records.length,1);
  const noGrant=await service.decide({credential:"valid",action:"case.write",resource:"case/42",purpose:"casework"});
  assert.equal(noGrant.allowed,false);
  assert.equal(noGrant.reason,"no_matching_grant");
});
test("BP42 explicit deny overrides allow and expired grants do not match", async () => {
  const grants=[
    {action:"case.read",resourcePattern:"case/*",purpose:"casework",effect:"allow"},
    {action:"case.read",resourcePattern:"case/42",purpose:"casework",effect:"deny"}
  ];
  const {service}=authFixture({grants});
  assert.equal((await service.decide({credential:"valid",action:"case.read",resource:"case/42",purpose:"casework"})).reason,"explicit_deny");
  const expired=authFixture({grants:[{action:"case.read",resourcePattern:"case/*",purpose:"casework",effect:"allow",expiresAt:new Date("2026-01-02T00:00:00Z")}]});
  assert.equal((await expired.service.decide({credential:"valid",action:"case.read",resource:"case/42",purpose:"casework",now:new Date("2026-02-01T00:00:00Z")})).reason,"no_matching_grant");
});
test("BP42 hidden truth requires player principal and exact bingo trigger", async () => {
  const grants=[{action:"reveal_hidden_truth",resourcePattern:"hidden_truth/*",purpose:"player-request",effect:"allow"}];
  const {service}=authFixture({grants});
  assert.equal((await service.decide({credential:"valid",action:"read",resource:"hidden_truth/case-1",purpose:"player-request"})).reason,"hidden_truth_requires_exact_player_trigger");
  assert.equal((await service.decide({credential:"valid",action:"reveal_hidden_truth",resource:"hidden_truth/case-1",purpose:"player-request",revealTrigger:"Bingo"})).allowed,false);
  assert.equal((await service.decide({credential:"valid",action:"reveal_hidden_truth",resource:"hidden_truth/case-1",purpose:"player-request",revealTrigger:"bingo"})).allowed,true);
  const officer=authFixture({grants,principalKind:"officer"});
  assert.equal((await officer.service.decide({credential:"valid",action:"reveal_hidden_truth",resource:"hidden_truth/case-1",purpose:"player-request",revealTrigger:"bingo"})).allowed,false);
});
test("BP42 session, step-up and audit failures fail closed", async () => {
  const grants=[{action:"sensitive.read",resourcePattern:"record/*",purpose:"review",effect:"allow"}];
  const weak=authFixture({grants});
  assert.equal((await weak.service.decide({credential:"valid",action:"sensitive.read",resource:"record/1",purpose:"review"})).reason,"step_up_authentication_required");
  const invalid=await weak.service.decide({credential:"bad",action:"sensitive.read",resource:"record/1",purpose:"review"});
  assert.equal(invalid.reason,"invalid_or_unverifiable_session");
  const brokenAudit=authFixture({grants,auditFails:true});
  const result=await brokenAudit.service.decide({credential:"valid",action:"sensitive.read",resource:"record/1",purpose:"review"});
  assert.equal(result.allowed,false);
  assert.equal(result.reason,"audit_unavailable");
});
test("BP42 grant-provider failures fail closed and are audited", async () => {
  const records=[];
  const service=new PlayerAuthorizationService(
    {verify:()=>({sessionId:"s",principalId:"p",principalKind:"player",principalStatus:"active",sessionStatus:"active",
      issuedAt:new Date("2026-01-01T00:00:00Z"),expiresAt:new Date("2027-01-01T00:00:00Z"),
      roles:new Set(),activePersonId:1,authenticationStrength:"standard",policyVersion:"1"})},
    {append:r=>records.push(r)},
    {matching:()=>{throw new Error("policy store offline");}}
  );
  const result=await service.decide({credential:"valid",action:"case.read",resource:"case/1",purpose:"casework"});
  assert.equal(result.allowed,false);
  assert.equal(result.reason,"policy_provider_unavailable");
  assert.equal(records.length,1);
  assert.equal(records[0].reason,"policy_provider_unavailable");
});
test("BP42 field projections expose only individually authorized fields", async () => {
  const grants=[{action:"person.read",resourcePattern:"person/1/field/public_name",purpose:"display",effect:"allow"}];
  const {service}=authFixture({grants});
  assert.deepEqual(await service.filterFields("valid",{public_name:"NPC",salary:5000},{action:"person.read",resource:"person/1",purpose:"display"}),{public_name:"NPC"});
  assert.deepEqual(await service.requireFields("valid",["public_name"],{action:"person.read",resource:"person/1",purpose:"display"}),["public_name"]);
  await assert.rejects(service.requireFields("valid",["salary"],{action:"person.read",resource:"person/1",purpose:"display"}),/BP42 denied field access/);
  await assert.rejects(service.filterFields("valid",{"bad-name":"value"},{action:"person.read",resource:"person/1",purpose:"display"}),/canonical identifiers/);
});
test("BP42 invalid grant-provider return values fail closed", async () => {
  const session={sessionId:"s",principalId:"p",principalKind:"player",principalStatus:"active",sessionStatus:"active",
    issuedAt:new Date("2026-01-01T00:00:00Z"),expiresAt:new Date("2027-01-01T00:00:00Z"),
    roles:new Set(),activePersonId:1,authenticationStrength:"standard",policyVersion:"1"};
  const service=new PlayerAuthorizationService({verify:()=>session},{append:()=>{}},{matching:()=>null});
  const result=await service.decide({credential:"valid",action:"case.read",resource:"case/1",purpose:"casework"});
  assert.equal(result.allowed,false);
  assert.equal(result.reason,"policy_provider_unavailable");
});

test("PostgreSQL session verifier hashes opaque credentials and restricts inactive-policy sessions", async () => {
  const calls=[];
  const db={query:async(sql,parameters=[])=>{
    calls.push({sql,parameters});
    if(sql.includes("FROM sw_auth.session")) return {rows:[{
      session_id:"session-1",principal_id:"principal-1",principal_kind:"officer",
      principal_status:"active",session_status:"active",
      issued_at:"2026-01-01T00:00:00Z",expires_at:"2027-01-01T00:00:00Z",
      active_person_id:77,principal_person_id:77,authentication_strength:"strong",
      policy_version:"policy-4",correlation_id:"corr-1",policy_active:false
    }]};
    return {rows:[{role_code:"investigator"},{role_code:"supervisor"}]};
  }};
  const session=await new PostgresPlayerSessionVerifier(db).verify("opaque-session-token");
  assert.equal(session.sessionStatus,"restricted");
  assert.equal(session.correlationId,"corr-1");
  assert.deepEqual([...session.roles],["investigator","supervisor"]);
  assert.equal(calls[0].parameters[0] instanceof Uint8Array,true);
  assert.notEqual(new TextDecoder().decode(calls[0].parameters[0]),"opaque-session-token");
});
test("PostgreSQL session verifier rejects an officer identity-binding mismatch", async () => {
  const db={query:async(sql)=>sql.includes("FROM sw_auth.session")?{rows:[{
    session_id:"s",principal_id:"p",principal_kind:"officer",principal_status:"active",session_status:"active",
    issued_at:"2026-01-01T00:00:00Z",expires_at:"2027-01-01T00:00:00Z",
    active_person_id:2,principal_person_id:1,authentication_strength:"standard",
    policy_version:"1",correlation_id:null,policy_active:true
  }]}:{rows:[]}};
  assert.equal(await new PostgresPlayerSessionVerifier(db).verify("token"),null);
});
test("PostgreSQL grant and audit adapters use scoped queries", async () => {
  const calls=[];
  const db={query:async(sql,parameters=[])=>{
    calls.push({sql,parameters});
    if(sql.includes("matching_permission_grants")) return {rows:[{
      grant_id:"g1",action:"case.read",resource_pattern:"case/*",purpose:"casework",
      effect:"allow",principal_id:"p1",principal_kind:"player",role_code:"dispatcher",
      expires_at:"2026-12-31T00:00:00Z"
    }]};
    return {rows:[]};
  }};
  const session={sessionId:"s1",principalId:"p1",principalKind:"player",principalStatus:"active",sessionStatus:"active",
    issuedAt:new Date("2026-01-01T00:00:00Z"),expiresAt:new Date("2027-01-01T00:00:00Z"),
    roles:new Set(["dispatcher"]),activePersonId:1,authenticationStrength:"standard",policyVersion:"1"};
  const grants=await new PostgresPlayerGrantProvider(db).matching({session,action:"case.read",resource:"case/1",purpose:"casework",at:new Date("2026-06-01T00:00:00Z")});
  assert.equal(grants[0].resourcePattern,"case/*");
  assert.deepEqual(calls[0].parameters,["s1","case.read","case/1","casework",new Date("2026-06-01T00:00:00Z")]);
  await new PostgresPlayerAuditSink(db).append({
    principalId:"p1",sessionId:"s1",action:"case.read",resource:"case/1",purpose:"casework",
    allowed:true,reason:"explicit_allow",policyVersion:"1",decidedAt:new Date("2026-06-01T00:00:00Z")
  });
  assert.match(calls[1].sql,/INSERT INTO sw_auth\.audit/);
  assert.equal(calls[1].parameters[6],true);
});

test("PostgreSQL session lifecycle issues opaque digest-only credentials transactionally", async () => {
  const calls=[];
  const tx={query:async(sql,parameters=[])=>{
    calls.push({sql,parameters});
    if(sql.includes("SELECT status FROM sw_auth.principal")) return {rows:[{status:"active"}]};
    if(sql.includes("SELECT policy_version")) return {rows:[{policy_version:"policy-9"}]};
    return {rows:[]};
  }};
  const db={transaction:async operation=>operation(tx),query:tx.query};
  const issued=await new (await import("../.test-build/player-postgres-security.js")).PostgresPlayerSessionLifecycle(db)
    .issue("123e4567-e89b-12d3-a456-426614174000",{activePersonId:9,authenticationStrength:"strong",now:new Date("2026-12-01T00:00:00Z")});
  assert.match(issued.credential,/^[A-Za-z0-9_-]{43}$/);
  assert.equal(issued.policyVersion,"policy-9");
  assert.equal(issued.expiresAt.toISOString(),"2026-12-01T12:00:00.000Z");
  assert.equal(calls.length,3);
  assert.equal(calls[2].parameters[2] instanceof Uint8Array,true);
  assert.notEqual(new TextDecoder().decode(calls[2].parameters[2]),issued.credential);
});
test("PostgreSQL session lifecycle refuses inactive principals and revokes only active sessions", async () => {
  const calls=[];
  const tx={query:async(sql,parameters=[])=>{
    calls.push({sql,parameters});
    if(sql.includes("SELECT status FROM sw_auth.principal")) return {rows:[{status:"suspended"}]};
    if(sql.includes("UPDATE sw_auth.session")) return {rows:[{session_id:"123e4567-e89b-12d3-a456-426614174000"}]};
    return {rows:[]};
  }};
  const lifecycle=new (await import("../.test-build/player-postgres-security.js")).PostgresPlayerSessionLifecycle({transaction:fn=>fn(tx),query:tx.query});
  await assert.rejects(lifecycle.issue("123e4567-e89b-12d3-a456-426614174000"),/missing or not active/);
  assert.equal(calls.some(x=>x.sql.includes("INSERT INTO sw_auth.session")),false);
  assert.equal(await lifecycle.revoke("123e4567-e89b-12d3-a456-426614174000",{principalId:"123e4567-e89b-12d3-a456-426614174000"}),true);
  assert.match(calls.at(-1).sql,/status IN \('active','restricted'\)/);
});

test("PostgreSQL player context resolves the immutable identity and former career stage", async () => {
  const db={query:async()=>({rows:[{player_id:"player-1",bound_person_id:77,principal_person_id:77,
    display_name:"Player",career_id:"career-1",career_stage:"serving",career_status:"ended",service_status:"separated"}]})};
  const context=await new PostgresPlayerContextResolver(db).resolve("123e4567-e89b-12d3-a456-426614174000",77);
  assert.equal(context.personId,77);
  assert.equal(context.profile.playerId,"player-1");
  assert.equal(context.profile.careerStage,"former");
});
test("PostgreSQL player context defaults to not_started and rejects missing or mismatched bindings", async () => {
  const noCareer={query:async()=>({rows:[{player_id:"player-2",bound_person_id:78,principal_person_id:78,
    display_name:"New Player",career_id:null,career_stage:null,career_status:null,service_status:null}]})};
  const context=await new PostgresPlayerContextResolver(noCareer).resolve("123e4567-e89b-12d3-a456-426614174000",78);
  assert.equal(context.profile.careerStage,"not_started");
  const mismatch={query:async()=>({rows:[{player_id:"player-2",bound_person_id:78,principal_person_id:79,
    display_name:"New Player",career_id:null,career_stage:null,career_status:null,service_status:null}]})};
  await assert.rejects(new PostgresPlayerContextResolver(mismatch).resolve("123e4567-e89b-12d3-a456-426614174000",78),PlayerContextError);
  const ambiguous={query:async()=>({rows:[{},{}]})};
  await assert.rejects(new PostgresPlayerContextResolver(ambiguous).resolve("123e4567-e89b-12d3-a456-426614174000",78),/missing or ambiguous/);
});

test("complete command parser returns catalogue metadata and rejects non-exact bingo", () => {
  const parsed=parsePlayerCommand('workspace operations');
  assert.equal(parsed.ok,true);
  assert.equal(parsed.command.token,"workspace");
  assert.equal(parsed.command.permissionAction,"player.command.workspace");
  assert.deepEqual(parsed.command.arguments,["operations"]);
  assert.deepEqual(parsePlayerCommand("BINGO"),{ok:false,error:"unknown_command"});
  assert.deepEqual(parsePlayerCommand("bingo "),{ok:false,error:"unknown_command"});
  assert.deepEqual(parsePlayerCommand("bingo"),{ok:true,command:{
    token:"bingo",arguments:[],originalText:"bingo",permissionAction:"reveal_hidden_truth",
    classification:"read_only",confirmationRequired:false,mayAdvanceTime:false
  }});
  assert.equal(parsePlayerCommand("finance commit").ok,false);
});

test("BP09 resource commands are parsed as read-only unit-scoped queries", () => {
  const readiness=parsePlayerCommand("resources readiness SWPS-UNIT-PATROL");
  assert.equal(readiness.ok,true);
  assert.equal(readiness.command.token,"resources");
  assert.equal(readiness.command.permissionAction,"bp09.resources.command");
  assert.deepEqual(readiness.command.arguments,["readiness","SWPS-UNIT-PATROL"]);
  const inventory=parsePlayerCommand("resources inventory SWPS-UNIT-PATROL");
  assert.equal(inventory.ok,true);
  assert.deepEqual(inventory.command.arguments,["inventory","SWPS-UNIT-PATROL"]);
  assert.equal(parsePlayerCommand("resources write SWPS-UNIT-PATROL").ok,false);
  assert.equal(parsePlayerCommand("resources readiness swps-unit-patrol").ok,false);
  assert.equal(parsePlayerCommand("resources readiness").ok,false);
});

test("authorized command gateway requires player and BP04 scoped grants before dispatch", async () => {
  const session={sessionId:"s",principalId:"p1",principalKind:"player",principalStatus:"active",sessionStatus:"active",
    issuedAt:new Date("2026-01-01T00:00:00Z"),expiresAt:new Date("2027-01-01T00:00:00Z"),
    roles:new Set(),activePersonId:1,authenticationStrength:"standard",policyVersion:"1"};
  const grants=[
    {action:"player.command.find",resourcePattern:"player:player-1",purpose:"gameplay",effect:"allow"},
    {action:"bp04.lookup.search.property",resourcePattern:"bp04:property:search",purpose:"player_property_lookup",effect:"allow"}
  ];
  const auth=new PlayerAuthorizationService({verify:()=>session},{append:()=>{}},grants);
  let executed=0,reset=0;
  const commands={profile:{playerId:"player-1"},execute:async line=>{executed++;return {ok:true,message:line};},
    bindBp42Authorizer:()=>({bound:true}),resetBp42Authorizer:()=>{reset++;}};
  const gateway=new AuthorizedPlayerCommandGateway(commands,auth,"p1");
  const ok=await gateway.execute("credential",'find property "Civic Terrace"');
  assert.equal(ok.ok,true);
  assert.equal(executed,1);
  assert.equal(reset,1);
  const deniedAuth=new PlayerAuthorizationService({verify:()=>session},{append:()=>{}},[
    {action:"player.command.find",resourcePattern:"player:player-1",purpose:"gameplay",effect:"allow"}
  ]);
  const denied=await new AuthorizedPlayerCommandGateway(commands,deniedAuth,"p1").execute("credential",'find property "Civic Terrace"');
  assert.equal(denied.message,"Access denied.");
  assert.equal(executed,1);
});
test("authorized command gateway preserves exact bingo-only hidden truth gate", async () => {
  const session={sessionId:"s",principalId:"p1",principalKind:"player",principalStatus:"active",sessionStatus:"active",
    issuedAt:new Date("2026-01-01T00:00:00Z"),expiresAt:new Date("2027-01-01T00:00:00Z"),
    roles:new Set(),activePersonId:1,authenticationStrength:"standard",policyVersion:"1"};
  const auth=new PlayerAuthorizationService({verify:()=>session},{append:()=>{}},[
    {action:"reveal_hidden_truth",resourcePattern:"player:player-1",purpose:"player_requested_reveal",effect:"allow"}
  ]);
  let executed=0;
  const commands={profile:{playerId:"player-1"},execute:()=>{executed++;return {ok:true,message:"revealed"};}};
  const gateway=new AuthorizedPlayerCommandGateway(commands,auth,"p1");
  assert.equal((await gateway.execute("credential","BINGO")).message,"Invalid command.");
  assert.equal((await gateway.execute("credential","bingo")).ok,true);
  assert.equal(executed,1);
});

test("TypeScript player runtime verifies player identity before composing the command application", async () => {
  const session={sessionId:"s",principalId:"p1",principalKind:"player",principalStatus:"active",sessionStatus:"active",
    issuedAt:new Date("2026-01-01T00:00:00Z"),expiresAt:new Date("2027-01-01T00:00:00Z"),
    roles:new Set(),activePersonId:77,authenticationStrength:"standard",policyVersion:"1"};
  const auth=new PlayerAuthorizationService({verify:()=>session},{append:()=>{}},[
    {action:"player.command.workspace",resourcePattern:"player:player-1",purpose:"gameplay",effect:"allow"}
  ]);
  let resolved=0,created=0,executed=0;
  const runtime=new PlayerCommandRuntime(
    {verify:credential=>credential==="valid"?session:null},
    {resolve:async(principalId,personId)=>{resolved++;assert.equal(principalId,"p1");assert.equal(personId,77);return {
      personId:77,profile:{playerId:"player-1",displayName:"Player",officerPersonId:77,careerId:null,careerStage:"not_started"}
    };}},
    auth,
    {create:async context=>{created++;assert.equal(context.personId,77);return {
      profile:{playerId:"player-1"},execute:async line=>{executed++;return {ok:true,message:line};}
    };}}
  );
  const result=await runtime.execute("valid","workspace operations");
  assert.equal(result.ok,true);
  assert.deepEqual([resolved,created,executed],[1,1,1]);
});
test("TypeScript player runtime denies non-player sessions and hides context failures", async () => {
  const officer={sessionId:"s",principalId:"p1",principalKind:"officer",principalStatus:"active",sessionStatus:"active",
    issuedAt:new Date("2026-01-01T00:00:00Z"),expiresAt:new Date("2027-01-01T00:00:00Z"),
    roles:new Set(),activePersonId:77,authenticationStrength:"standard",policyVersion:"1"};
  const auth=new PlayerAuthorizationService({verify:()=>officer},{append:()=>{}},[]);
  let created=0;
  const factory={create:()=>{created++;return {profile:{playerId:"p1"},execute:()=>({ok:true,message:"unexpected"})};}};
  const resolver={resolve:async()=>{throw new PlayerContextError("private detail");}};
  const denied=await new PlayerCommandRuntime({verify:()=>officer},{resolve:async()=>({})},auth,factory).execute("valid","workspace operations");
  assert.equal(denied.message,"Access denied.");
  assert.equal(created,0);
  const hidden=await new PlayerCommandRuntime({verify:()=>({...officer,principalKind:"player"})},resolver,auth,factory).execute("valid","workspace operations");
  assert.equal(hidden.message,"Access denied.");
});
test("TypeScript player runtime only permits test principals when explicitly enabled", async () => {
  const testSession={sessionId:"s",principalId:"p1",principalKind:"test",principalStatus:"active",sessionStatus:"active",
    issuedAt:new Date("2026-01-01T00:00:00Z"),expiresAt:new Date("2027-01-01T00:00:00Z"),
    roles:new Set(),activePersonId:77,authenticationStrength:"standard",policyVersion:"1"};
  const auth=new PlayerAuthorizationService({verify:()=>testSession},{append:()=>{}},[
    {action:"player.command.workspace",resourcePattern:"player:player-1",purpose:"gameplay",effect:"allow"}
  ]);
  const deps={verify:()=>testSession};
  const resolver={resolve:async()=>({personId:77,profile:{playerId:"player-1"}})};
  const factory={create:()=>({profile:{playerId:"player-1"},execute:()=>({ok:true,message:"ok"})})};
  assert.equal((await new PlayerCommandRuntime(deps,resolver,auth,factory).execute("valid","workspace operations")).message,"Access denied.");
  assert.equal((await new PlayerCommandRuntime(deps,resolver,auth,factory,{allowTestPrincipals:true}).execute("valid","workspace operations")).ok,true);
});

test("TypeScript workspace navigation matches the bounded Python history model", () => {
  const start=new WorkspaceNavigation();
  const operations=start.select("operations");
  assert.equal(operations.current,"operations");
  assert.equal(operations.back().current,"home");
  assert.equal(operations.select("operations"),operations);
  let nav=start;
  for(const id of ["operations","cases","people","evidence-scenes","department","legal-custody","resources-finance","reports-notifications","system-status","home","operations","cases","people","evidence-scenes","department","legal-custody","resources-finance","reports-notifications","system-status"]) nav=nav.select(id);
  assert.equal(nav.history.length,16);
  assert.throws(()=>new WorkspaceNavigation("unknown"),/unknown workspace/);
  assert.throws(()=>start.select("unknown"),/unknown workspace identifier/);
});
test("TypeScript workspace presentation preserves navigation-only disclosures", () => {
  const catalogue=renderWorkspaceCatalogue("home");
  assert.match(catalogue,/> home/);
  assert.match(catalogue,/NOT CONNECTED — navigation only/);
  const home=renderHome({playerId:"player-1",displayName:"Player",careerStage:"not_started"},
    {lifecycle:{value:"active"},playerPresent:true,worldTick:42},new WorkspaceNavigation());
  assert.match(home,/World tick: 42/);
  assert.match(home,/No simulation time advances from this screen/);
});

test("TypeScript command help is catalogue-driven and hides the bingo trigger", () => {
  const help=renderCommandHelp();
  assert.match(help,/^Saltwater commands/);
  assert.match(help,/workspace <id>/);
  assert.match(help,/travel \[start car\|walk/);
  assert.equal(help.includes("bingo"),false);
  assert.ok(help.includes("resources [readiness|inventory <unit-id>]"));
});

test("TypeScript player interface handles help, profile, workspace and runtime status", async () => {
  const state={lifecycle:"ready",playerPresent:false,worldTick:5,calendarDay:2,minuteOfDay:90};
  const kernel={status:async()=>({...state}),transition:async(target,present)=>{state.lifecycle=target;state.playerPresent=present;return {...state};}};
  const ui=new PlayerCommandInterface(kernel,{playerId:"player-1",displayName:"Player",officerPersonId:null,careerId:null,careerStage:"not_started"});
  assert.match((await ui.execute("help")).message,/Saltwater commands/);
  assert.match((await ui.execute("profile")).message,/Officer person ID: not assigned/);
  assert.match((await ui.execute("status")).message,/Calendar: day 2, minute 90/);
  assert.match((await ui.execute("home")).message,/World tick: 5/);
  await ui.execute("workspace operations");
  assert.match((await ui.execute("where")).message,/operations/);
  await ui.execute("back");
  assert.match((await ui.execute("where")).message,/home/);
});
test("TypeScript player interface preserves lifecycle transition behaviour", async () => {
  const state={lifecycle:"stopped",playerPresent:false,worldTick:21,calendarDay:1,minuteOfDay:0};
  const kernel={status:async()=>({...state}),transition:async(target,present)=>{state.lifecycle=target;state.playerPresent=present;return {...state};}};
  const ui=new PlayerCommandInterface(kernel,{playerId:"player-1",displayName:"Player",officerPersonId:1,careerId:null,careerStage:"not_started"});
  assert.match((await ui.execute("start")).message,/world tick 21/);
  assert.equal(state.lifecycle,"running");
  assert.equal(state.playerPresent,true);
  assert.equal((await ui.execute("pause")).message,"Simulation paused. World time is frozen.");
  assert.match((await ui.execute("start")).message,/Use resume/);
  assert.match((await ui.execute("resume")).message,/resumed/);
  const quit=await ui.execute("quit");
  assert.equal(quit.quitRequested,true);
  assert.equal(state.lifecycle,"stopped");
  assert.equal(state.playerPresent,false);
});
test("TypeScript player interface delegates recruitment and hidden-truth services", async () => {
  const kernel={status:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0}),
    transition:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0})};
  const calls=[];
  const recruitment={requestIntake:async(...args)=>{calls.push(args);return "INTAKE-1";},
    status:async()=>[{intakeStatus:"pending",requestedTick:3,careerId:null}]};
  const ui=new PlayerCommandInterface(kernel,{playerId:"player-1",displayName:"Player",officerPersonId:null,careerId:null,careerStage:"not_started"},
    recruitment,async playerId=>`Truth for ${playerId}`);
  assert.match((await ui.execute("recruit")).message,/INTAKE-1 is pending/);
  assert.equal(calls[0][2],"recruit-request:player-1");
  assert.match((await ui.execute("career")).message,/appointment outcome is pending/);
  assert.equal((await ui.execute("bingo")).message,"Truth for player-1");
});

function fakeRuntimeDatabase(initial) {
  const state={state:initial.state,player_present:initial.player_present,bootstrap_open:initial.bootstrap_open??false,
    world_tick:initial.world_tick??0,calendar_day:initial.calendar_day??0,minute_of_day:initial.minute_of_day??0,last_event_id:null};
  const events=[];
  let nextEvent=100;
  const query=async(sql,parameters=[])=>{
    if(sql.includes("UPDATE sw_runtime.state SET state=")){state.state=parameters[0];state.player_present=parameters[1];return {rows:[]};}
    if(sql.includes("UPDATE sw_runtime.state SET world_tick=")){state.world_tick=parameters[0];return {rows:[]};}
    if(sql.includes("UPDATE sw_runtime.state SET last_event_id=")){state.last_event_id=parameters[0];return {rows:[]};}
    if(sql.includes("UPDATE sw_runtime.state SET bootstrap_open=false")){state.bootstrap_open=false;return {rows:[]};}
    if(sql.includes("FROM sw_runtime.state")) return {rows:[{...state}]};
    if(sql.includes("SELECT event_type_id")) return {rows:[{event_type_id:1}]};
    if(sql.includes("INSERT INTO sw_core.simulation_event")) {
      const eventId=nextEvent++;events.push({eventId,sql,parameters});return {rows:[{event_id:eventId}]};
    }
    if(sql.includes("FROM sw_core.simulation_event")||sql.includes("FROM sw_people.person_movement_event")) return {rows:[]};
    return {rows:[]};
  };
  const db={query,transaction:async operation=>operation({query})};
  return {db,state,events};
}
test("PostgreSQL runtime store applies lifecycle transitions and records lifecycle events", async () => {
  const fake=fakeRuntimeDatabase({state:2,player_present:true,world_tick:8});
  const store=new PostgresRuntimeStore(fake.db);
  const paused=await store.transition("paused",true);
  assert.equal(paused.lifecycle,"paused");
  assert.equal(paused.playerPresent,true);
  assert.equal(fake.events.length,1);
  assert.equal(fake.events[0].parameters[0],1);
  await assert.rejects(store.transition("stopped",true),KernelError);
});
test("PostgreSQL runtime store advances exactly one tick and keeps event/state atomic", async () => {
  const fake=fakeRuntimeDatabase({state:2,player_present:true,world_tick:4});
  const store=new PostgresRuntimeStore(fake.db);
  const event={eventId:0,code:"CLOCK_ADVANCE",worldTick:5,occurredAtTick:5,causationId:null,
    correlationId:null,idempotencyKey:null,subjectKind:null,subjectId:null,sourceRef:null,attributes:{}};
  const state=await store.appendTick(event);
  assert.equal(state.worldTick,5);
  assert.equal(state.lastEventId,100);
  assert.equal(fake.events.length,1);
  const frozen=fakeRuntimeDatabase({state:3,player_present:false,world_tick:4});
  await assert.rejects(new PostgresRuntimeStore(frozen.db).appendTick(event),/world time is frozen/);
});
test("RuntimeKernel façade creates event and clock payloads from the committed snapshot", async () => {
  const calls=[];
  const store={snapshot:async()=>({lifecycle:"running",playerPresent:true,bootstrapOpen:false,worldTick:9,calendarDay:1,minuteOfDay:4,lastEventId:5}),
    closeBootstrap:async()=>({}),transition:async()=>({}),
    appendEvent:async event=>{calls.push(event);return {...event,eventId:77};},
    appendTick:async event=>{calls.push(event);return {worldTick:event.worldTick};}};
  const kernel=new RuntimeKernel(store);
  const recorded=await kernel.record("CASE_NOTE",{idempotencyKey:"note-1",subjectKind:"case",subjectId:4});
  assert.equal(recorded.eventId,77);
  assert.equal(calls[0].worldTick,9);
  const advanced=await kernel.advanceTick({idempotencyKey:"tick-1"});
  assert.equal(advanced.worldTick,10);
  assert.equal(calls[1].code,"CLOCK_ADVANCE");
});

test("Hyperdrive SQL executor scopes clients and commits transactions", async () => {
  const clients=[];
  const factory=connectionString=>{
    const calls=[];
    const client={calls,connect:async()=>calls.push("connect"),query:async(sql,parameters=[])=>{calls.push({sql,parameters});return {rows:[{value:1}]}},end:async()=>calls.push("end")};
    clients.push({connectionString,client});return client;
  };
  const db=new HyperdriveSqlExecutor({connectionString:"postgres://test"},factory);
  assert.deepEqual(await db.query("SELECT 1"),{rows:[{value:1}]});
  const value=await db.transaction(async tx=>{
    const rows=await tx.query("SELECT 2",[2]);
    return rows.rows[0].value;
  });
  assert.equal(value,1);
  assert.deepEqual(clients[0].client.calls,["connect",{sql:"SELECT 1",parameters:[]},"end"]);
  assert.deepEqual(clients[1].client.calls,["connect",{sql:"BEGIN",parameters:[]},{sql:"SELECT 2",parameters:[2]},{sql:"COMMIT",parameters:[]},"end"]);
  assert.equal(clients[0].connectionString,"postgres://test");
});
test("Hyperdrive SQL executor rolls back failed transactions and validates binding", async () => {
  const calls=[];
  const db=new HyperdriveSqlExecutor({connectionString:"postgres://test"},()=>({
    connect:async()=>calls.push("connect"),
    query:async sql=>{calls.push(sql);if(sql==="SELECT broken")throw new Error("query failed");return {rows:[]};},
    end:async()=>calls.push("end")
  }));
  await assert.rejects(db.transaction(tx=>tx.query("SELECT broken")),/query failed/);
  assert.deepEqual(calls,["connect","BEGIN","SELECT broken","ROLLBACK","end"]);
  assert.throws(()=>new HyperdriveSqlExecutor({connectionString:""}),/not configured/);
});

test("PostgreSQL recruitment adapter requests intake with an idempotency key", async () => {
  let call;
  const service=new PostgresRecruitmentService({query:async(sql,parameters)=>{call={sql,parameters};return {rows:[{intake_id:"123e4567-e89b-12d3-a456-426614174001"}]};}});
  const id=await service.requestIntake("123e4567-e89b-12d3-a456-426614174000"," Player ","recruit-request:123e4567-e89b-12d3-a456-426614174000");
  assert.equal(id,"123e4567-e89b-12d3-a456-426614174001");
  assert.match(call.sql,/sw_police\.request_recruit_intake/);
  assert.equal(call.parameters[1],"Player");
  await assert.rejects(service.requestIntake("not-a-uuid","Player","short"),/UUID/);
});
test("PostgreSQL recruitment adapter maps career status and sanitizes database errors", async () => {
  const service=new PostgresRecruitmentService({query:async()=>({rows:[{
    player_id:"123e4567-e89b-12d3-a456-426614174000",intake_id:"123e4567-e89b-12d3-a456-426614174001",
    intake_status:"pending",requested_tick:"14",career_id:null,career_stage:null,career_status:null,
    started_tick:null,person_id:null,service_number:null,service_standing:null,service_status:null,supervisor_person_id:null
  }]})});
  const status=await service.status("123e4567-e89b-12d3-a456-426614174000");
  assert.equal(status[0].requestedTick,14);
  assert.equal(status[0].careerId,null);
  const broken=new PostgresRecruitmentService({query:async()=>{throw new Error("sensitive database detail");}});
  await assert.rejects(broken.status("123e4567-e89b-12d3-a456-426614174000"),error=>{
    assert.equal(error instanceof RecruitmentError,true);
    assert.equal(error.message,"career status lookup failed");
    return true;
  });
});

test("TypeScript player interface treats empty input as a harmless prompt", async () => {
  const kernel={status:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0}),
    transition:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0})};
  const ui=new PlayerCommandInterface(kernel,{playerId:"player-1",displayName:"Player",officerPersonId:null,careerId:null,careerStage:"not_started"});
  const response=await ui.execute("   ");
  assert.equal(response.ok,true);
  assert.equal(response.message,"Enter a command. Type help for the list.");
});

test("TypeScript player interface fails closed on BP42 source, target, exhibit and field checks", async () => {
  const kernel={status:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0}),
    transition:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0})};
  const ui=new PlayerCommandInterface(kernel,{playerId:"player-1",displayName:"Player",officerPersonId:1,careerId:null,careerStage:"serving"});
  assert.equal(await ui.bp42Allowed("read","source:1","case:source"),false);
  const calls=[];
  ui.setBp42Authorizer(async(action,resource,purpose)=>{calls.push({action,resource,purpose});return resource!=="source:blocked";});
  await ui.bp42Sources(["S-1","source:S-2",""]);
  await ui.bp42Target("PERSON","P-1","investigation");
  await ui.bp42Exhibits(["EX-1"],"evidence");
  const visible=await ui.bp42FilterFields({name:"NPC",salary:5000},"person.read","person:P-1","display");
  assert.deepEqual(visible,{name:"NPC",salary:5000});
  assert.equal(calls.some(x=>x.resource==="person:P-1"),true);
  assert.equal(calls.some(x=>x.resource==="exhibit:EX-1"),true);
  ui.setBp42Authorizer(async()=>false);
  await assert.rejects(ui.bp42Require("read","case:1","casework"),/BP42 access denied/);
});

test("BP05 Chief renewal service reads one player-bound offer and records decisions", async () => {
  const calls=[];
  const db={query:async(sql,parameters=[])=>{
    calls.push({sql,parameters});
    if(sql.includes("player_chief_renewal_offer")) return {rows:[{term_id:"123e4567-e89b-12d3-a456-426614174001",due_tick:"120",offer_reason:"term due"}]};
    return {rows:[{event_id:"88"}]};
  }};
  const service=new PostgresPlayerChiefRenewalService(db,"123e4567-e89b-12d3-a456-426614174000");
  const offer=await service.pendingOffer();
  assert.equal(offer.dueTick,120);
  assert.equal(offer.offerReason,"term due");
  assert.equal(await service.respond("accept"),88);
  assert.deepEqual(calls[1].parameters,["123e4567-e89b-12d3-a456-426614174000","accept"]);
  await assert.rejects(service.respond("maybe"),/accept or reject/);
});
test("BP05 Chief renewal service fails closed for ambiguous and unavailable offers", async () => {
  const ambiguous=new PostgresPlayerChiefRenewalService({query:async()=>({rows:[{},{}]})},"123e4567-e89b-12d3-a456-426614174000");
  await assert.rejects(ambiguous.pendingOffer(),/More than one active/);
  const broken=new PostgresPlayerChiefRenewalService({query:async()=>{throw new Error("secret SQL details");}},"123e4567-e89b-12d3-a456-426614174000");
  await assert.rejects(broken.pendingOffer(),error=>error instanceof ChiefRenewalDecisionError&&error.message==="Chief renewal offer could not be read");
  await assert.rejects(broken.respond("reject"),error=>error instanceof ChiefRenewalDecisionError&&error.message.includes("not recorded"));
});

test("TypeScript player interface routes Chief renewal status, acceptance and rejection", async () => {
  const kernel={status:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0}),
    transition:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0})};
  const decisions=[];
  const chief={pendingOffer:async()=>({termId:"TERM-1",dueTick:500,offerReason:"term due"}),
    respond:async decision=>{decisions.push(decision);return 91;}};
  const ui=new PlayerCommandInterface(kernel,{playerId:"player-1",displayName:"Player",officerPersonId:1,careerId:"career-1",careerStage:"serving"},
    null,null,new Map(),chief);
  assert.match((await ui.execute("chief status")).message,/TERM-1 is due at tick 500/);
  assert.match((await ui.execute("chief accept")).message,/was accepted. Event 91 recorded/);
  assert.match((await ui.execute("chief reject")).message,/succession cycle will open at the next term boundary/);
  assert.deepEqual(decisions,["accept","reject"]);
});
test("TypeScript player interface does not invent a Chief renewal offer", async () => {
  const kernel={status:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0}),
    transition:async()=>({lifecycle:"ready",playerPresent:false,worldTick:0,calendarDay:0,minuteOfDay:0})};
  const ui=new PlayerCommandInterface(kernel,{playerId:"player-1",displayName:"Player",officerPersonId:null,careerId:null,careerStage:"not_started"},
    null,null,new Map(),{pendingOffer:async()=>null,respond:async()=>1});
  assert.equal((await ui.execute("chief status")).message,"No Chief renewal offer is currently pending for your character.");
});

test("TypeScript BP01 foundational canon preserves Saltwater population and single-player invariants", () => {
  assert.equal(FOUNDATIONAL_CANON.openingPopulation,9500);
  assert.equal(FOUNDATIONAL_CANON.populationCap,10000);
  assert.equal(FOUNDATIONAL_CANON.minimumDistinctBusinesses,10000);
  assert.equal(FOUNDATIONAL_CANON.universalNamingStandard,"SW-UNS-001");
  assert.equal(FOUNDATIONAL_CANON.humanPlayerCount,1);
  assert.doesNotThrow(()=>validateFoundationalCanon());
  assert.throws(()=>validateFoundationalCanon({...FOUNDATIONAL_CANON,playableCityCount:2}),/exactly one playable city/);
  assert.throws(()=>validateFoundationalCanon({...FOUNDATIONAL_CANON,openingPopulation:9000}),/cohorts do not reconcile/);
});

test("PostgreSQL player activation binds accepted identity and issues session in one transaction", async () => {
  const calls=[];
  const tx={query:async(sql,parameters=[])=>{
    calls.push({sql,parameters});
    if(sql.includes("bind_accepted_identity")) return {rows:[{person_id:77}]};
    if(sql.includes("SELECT status FROM sw_auth.principal")) return {rows:[{status:"active"}]};
    if(sql.includes("SELECT policy_version")) return {rows:[{policy_version:"policy-1"}]};
    return {rows:[]};
  }};
  let transactions=0;
  const db={query:tx.query,transaction:async operation=>{transactions++;return operation(tx);}};
  const activated=await new PostgresPlayerActivationService(db).activate(
    "123e4567-e89b-12d3-a456-426614174000","123e4567-e89b-12d3-a456-426614174001",
    {activePersonId:77,authenticationStrength:"strong",now:new Date("2026-12-01T00:00:00Z")}
  );
  assert.equal(activated.personId,77);
  assert.equal(activated.session.policyVersion,"policy-1");
  assert.equal(transactions,1);
  assert.equal(calls[0].sql.includes("bind_accepted_identity"),true);
  assert.equal(calls.some(x=>x.sql.includes("INSERT INTO sw_auth.session")),true);
});
test("PostgreSQL player activation rolls back when identity binding is absent", async () => {
  let committed=false,rolledBack=false;
  const db={query:async()=>({rows:[]}),transaction:async operation=>{
    try {const value=await operation({query:async()=>({rows:[]})});committed=true;return value;}
    catch(error){rolledBack=true;throw error;}
  }};
  await assert.rejects(new PostgresPlayerActivationService(db).activate(
    "123e4567-e89b-12d3-a456-426614174000","123e4567-e89b-12d3-a456-426614174001"
  ),PlayerActivationError);
  assert.equal(committed,false);
  assert.equal(rolledBack,true);
});

test("PostgreSQL player runtime composition requires an application factory and remains lazy", () => {
  let clients=0;
  const clientFactory=()=>{clients++;throw new Error("database should not connect during composition");};
  assert.throws(()=>createPostgresPlayerRuntime({connectionString:"postgres://test"},null),/complete PlayerApplicationFactory/);
  const composed=createPostgresPlayerRuntime({connectionString:"postgres://test"},{create:()=>({
    profile:{playerId:"player-1"},execute:()=>({ok:true,message:"ok"})
  })},{clientFactory,policyVersion:"bp42-v1"});
  assert.equal(composed.authorization instanceof PlayerAuthorizationService,true);
  assert.equal(composed.sessionLifecycle!==null,true);
  assert.equal(composed.activation!==null,true);
  assert.equal(composed.runtime!==null,true);
  assert.equal(clients,0);
});

test("PostgreSQL application factory refuses a reduced command implementation", () => {
  const db={query:async()=>({rows:[]}),transaction:async operation=>operation({query:async()=>({rows:[]})})};
  assert.equal(REQUIRED_PLAYER_DOMAIN_TOKENS.includes("find"),true);
  assert.equal(REQUIRED_PLAYER_DOMAIN_TOKENS.includes("chief"),true);
  assert.throws(()=>new PostgresPlayerApplicationFactory(db,new Map(),()=>""),error=>{
    assert.equal(error instanceof IncompletePlayerApplicationError,true);
    assert.equal(error.missing.includes("find"),true);
    return true;
  });
});
test("PostgreSQL application factory builds only after all domain handlers are registered", async () => {
  const db={query:async()=>({rows:[]}),transaction:async operation=>operation({query:async()=>({rows:[]})})};
  const handlers=new Map(REQUIRED_PLAYER_DOMAIN_TOKENS.map(token=>[token,async()=>({ok:true,message:`handled ${token}`})]));
  const factory=new PostgresPlayerApplicationFactory(db,handlers,playerId=>`truth ${playerId}`);
  const app=factory.create({personId:77,profile:{playerId:"123e4567-e89b-12d3-a456-426614174000",
    displayName:"Player",officerPersonId:77,careerId:null,careerStage:"not_started"}});
  assert.equal((await app.execute("help")).ok,true);
  assert.equal((await app.execute("bingo")).message,"truth 123e4567-e89b-12d3-a456-426614174000");
});

function chiefMetrics(value) { return Object.fromEntries(INTERVIEW_METRICS.map(name=>[name,value])); }
test("BP05 Chief selection uses first eligible service-year cohort and rank-only shortlist", () => {
  const selection=selectChief([
    {personnelId:"P-1",serviceNumber:"S1",serviceYear:35,rankOrder:8,interviewMetrics:chiefMetrics(60)},
    {personnelId:"P-2",serviceNumber:"S2",serviceYear:35,rankOrder:9,interviewMetrics:chiefMetrics(70)},
    {personnelId:"P-3",serviceNumber:"S3",serviceYear:35,rankOrder:7,interviewMetrics:chiefMetrics(90)},
    {personnelId:"P-4",serviceNumber:"S4",serviceYear:35,rankOrder:6,interviewMetrics:chiefMetrics(100)},
    {personnelId:"P-5",serviceNumber:"S5",serviceYear:34,rankOrder:9,interviewMetrics:chiefMetrics(100)}
  ]);
  assert.equal(selection.selectedPersonnelId,"P-3");
  assert.deepEqual(selection.shortlistPersonnelIds,["P-2","P-1","P-3"]);
  assert.equal(selection.cohortYear,35);
  assert.equal(selection.selectionRoute,"service_year_interview");
});
test("BP05 Chief selection falls back below 30 service years without demanding interviews", () => {
  const selection=selectChief([
    {personnelId:"P-2",serviceNumber:"S2",serviceYear:29,rankOrder:7},
    {personnelId:"P-1",serviceNumber:"S1",serviceYear:20,rankOrder:9}
  ]);
  assert.equal(selection.selectedPersonnelId,"P-1");
  assert.equal(selection.selectionRoute,"highest_rank_below_30_years");
  assert.equal(selection.cohortYear,null);
  assert.deepEqual(selection.interviewScores,[]);
});
test("BP05 Chief selection rejects duplicate identities and incomplete shortlist assessments", () => {
  assert.throws(()=>selectChief([
    {personnelId:"P-1",serviceNumber:"S1",serviceYear:35,rankOrder:9},
    {personnelId:"P-1",serviceNumber:"S2",serviceYear:34,rankOrder:8}
  ]),ChiefSelectionError);
  assert.throws(()=>selectChief([{personnelId:"P-1",serviceNumber:"S1",serviceYear:35,rankOrder:9}]),/no interview assessment/);
  assert.throws(()=>selectChief([{personnelId:"P-1",serviceNumber:"S1",serviceYear:36,rankOrder:9}]),/service_year/);
  assert.throws(()=>selectChief([{personnelId:"P-1",serviceNumber:"S1",serviceYear:35,rankOrder:9,interviewMetrics:{bad:1}}]),/must contain exactly/);
});

test("end-to-end TypeScript PostgreSQL runtime authenticates and executes a player help command", async () => {
  const playerId="123e4567-e89b-12d3-a456-426614174001";
  const principalId="123e4567-e89b-12d3-a456-426614174000";
  const sessionId="123e4567-e89b-12d3-a456-426614174002";
  const calls=[];
  const clientFactory=()=>{
    const client={connect:async()=>{},end:async()=>{},query:async(sql,parameters=[])=>{
      calls.push({sql,parameters});
      if(sql.includes("FROM sw_auth.session")) return {rows:[{
        session_id:sessionId,principal_id:principalId,principal_kind:"player",principal_status:"active",
        session_status:"active",issued_at:"2026-01-01T00:00:00Z",expires_at:"2027-01-01T00:00:00Z",
        active_person_id:77,principal_person_id:77,authentication_strength:"standard",
        policy_version:"bp42-v1",correlation_id:"corr-1",policy_active:true
      }]};
      if(sql.includes("FROM sw_auth.principal_role")) return {rows:[]};
      if(sql.includes("FROM sw_player.identity_binding")) return {rows:[{
        player_id:playerId,bound_person_id:77,principal_person_id:77,display_name:"Player",
        career_id:null,career_stage:null,career_status:null,service_status:null
      }]};
      if(sql.includes("matching_permission_grants")) return {rows:[{
        grant_id:"g1",action:"player.command.help",resource_pattern:`player:${playerId}`,
        purpose:"gameplay",effect:"allow",principal_id:principalId,principal_kind:"player",
        role_code:null,expires_at:null
      }]};
      return {rows:[]};
    }};
    return client;
  };
  const handlers=new Map(REQUIRED_PLAYER_DOMAIN_TOKENS.map(token=>[token,async()=>({ok:true,message:"domain handler"})]));
  const applicationFactory=database=>new PostgresPlayerApplicationFactory(database,handlers,()=> "hidden truth");
  const composed=createPostgresPlayerRuntime({connectionString:"postgres://test"},applicationFactory,{clientFactory,policyVersion:"bp42-v1"});
  const result=await composed.runtime.execute("opaque-player-credential","help");
  assert.equal(result.ok,true);
  assert.match(result.message,/Saltwater commands/);
  assert.equal(calls.some(x=>x.sql.includes("INSERT INTO sw_auth.audit")),true);
  assert.equal(calls.some(x=>x.parameters.some(value=>String(value).includes("opaque-player-credential"))),false);
});

test("BP05 PostgreSQL succession cycle freezes the first eligible service-year shortlist", async () => {
  const tick=500;
  const termId="123e4567-e89b-12d3-a456-426614174000";
  const candidates=[
    {personnel_id:"123e4567-e89b-12d3-a456-426614174011",service_number:"S1",rank_order:9},
    {personnel_id:"123e4567-e89b-12d3-a456-426614174012",service_number:"S2",rank_order:8},
    {personnel_id:"123e4567-e89b-12d3-a456-426614174013",service_number:"S3",rank_order:7},
    {personnel_id:"123e4567-e89b-12d3-a456-426614174014",service_number:"S4",rank_order:6},
    {personnel_id:"123e4567-e89b-12d3-a456-426614174015",service_number:"S5",rank_order:9}
  ];
  let stored;
  const query=async(sql,parameters=[])=>{
    if(sql.includes("FROM sw_police.chief_term t"))return {rows:[{term_id:termId,ends_at_tick_exclusive:tick,cycle_id:null,opened_tick:null,terminal_kind:"term_ended_retirement"}]};
    if(sql.includes("FROM sw_police.career_rank_assignment"))return {rows:candidates};
    if(sql.includes("record_chief_selection_cycle")){stored=JSON.parse(parameters[4]);return {rows:[{cycle_id:parameters[0]}]};}
    return {rows:[]};
  };
  const db={query,transaction:async operation=>operation({query})};
  const reader={read:async personnelId=>({personnelId,serviceState:"active",status:"resolved",
    projection:{retirementDue:false,completedServiceYears:personnelId==="123e4567-e89b-12d3-a456-426614174015"?33:34}})};
  const service=new PostgresChiefSelectionCycleService(db,reader,{status:async()=>({worldTick:tick})},"assessor-1");
  const cycle=await service.openForCurrentOutgoingTerm();
  assert.equal(cycle,"12bdc17a-12c9-56d8-b85a-452a4c9fe220");
  assert.deepEqual(stored.map(row=>row.personnel_id),["123e4567-e89b-12d3-a456-426614174011","123e4567-e89b-12d3-a456-426614174012","123e4567-e89b-12d3-a456-426614174013"]);
  assert.equal(stored[0].service_year,35);
});
test("BP05 succession cycle rejects ambiguous outgoing terms and unresolved BP07 history", async () => {
  const ambiguousDb={query:async()=>({rows:[{term_id:"t1",ends_at_tick_exclusive:5},{term_id:"t2",ends_at_tick_exclusive:5}]}),
    transaction:async operation=>operation({query:async()=>({rows:[{term_id:"t1",ends_at_tick_exclusive:5},{term_id:"t2",ends_at_tick_exclusive:5}]})})};
  const clock={status:async()=>({worldTick:5})};
  const ambiguous=new PostgresChiefSelectionCycleService(ambiguousDb,{read:()=>null},clock,"assessor");
  await assert.rejects(ambiguous.openForCurrentOutgoingTerm(),/exactly one outgoing Chief term/);
  const unresolvedDb={query:async()=>({rows:[]}),transaction:async operation=>operation({query:async sql=>{
    if(sql.includes("FROM sw_police.chief_term t"))return {rows:[{term_id:"123e4567-e89b-12d3-a456-426614174000",ends_at_tick_exclusive:5,cycle_id:null,opened_tick:null}]};
    if(sql.includes("FROM sw_police.career_rank_assignment"))return {rows:[{personnel_id:"123e4567-e89b-12d3-a456-426614174011",service_number:"S1",rank_order:9}]};
    return {rows:[]};
  }})};
  const unresolved=new PostgresChiefSelectionCycleService(unresolvedDb,{read:id=>({personnelId:id,serviceState:"active",status:"unresolved"})},clock,"assessor");
  await assert.rejects(unresolved.openForCurrentOutgoingTerm(),/BP07 service-year history.*unresolved/);
});
test("BP05 succession cycle records only shortlisted officers' six interview metrics", async () => {
  const cycleId="123e4567-e89b-12d3-a456-426614174010";
  let recorded;
  const db={query:async(sql,parameters=[])=>{
    if(sql.includes("FROM sw_police.chief_selection_cycle"))return {rows:[{cycle_id:cycleId,
      shortlist:[{personnel_id:"123e4567-e89b-12d3-a456-426614174011",service_number:"S1",rank_order:9,service_year:35}],
      selection_route:"service_year_interview"}]};
    if(sql.includes("record_chief_interview_assessment")){recorded=JSON.parse(parameters[4]);return {rows:[{assessment_id:parameters[0]}]};}
    return {rows:[]};
  },transaction:async operation=>operation({query:async()=>({rows:[]})})};
  const service=new PostgresChiefSelectionCycleService(db,{read:()=>null},{status:async()=>({worldTick:10})},"assessor-1");
  const scores=[90,80,70,60,50,40];
  const id=await service.recordInterview("123e4567-e89b-12d3-a456-426614174011",scores);
  assert.match(id,/^[0-9a-f-]{36}$/);
  assert.equal(recorded.leadership_and_command,90);
  assert.equal(recorded.strategic_and_administrative_performance,40);
  await assert.rejects(service.recordInterview("123e4567-e89b-12d3-a456-426614174012",scores),/not on the frozen Chief shortlist/);
  await assert.rejects(service.recordInterview("123e4567-e89b-12d3-a456-426614174011",[1,2]),/exactly six/);
});

test("BP05 Chief selection handler applies BP42 checks before opening cycle and recording interviews", async () => {
  const calls=[];
  const service={openForCurrentOutgoingTerm:async()=> "cycle-1",currentCycle:async()=>({shortlist:[{personnel_id:"P-1"},{personnel_id:"P-2"}]}),renderCurrentCycle:async()=>"Frozen shortlist",
    recordInterview:async(personnelId,scores)=>{calls.push({personnelId,scores});return "assessment-1";}};
  const authorizations=[];
  const context={bp05RequireSelectionRead:async()=>authorizations.push(["selection-read"]),
    bp42Require:async(...args)=>authorizations.push(args)};
  const handler=createChiefSelectionDomainHandler(service);
  const selection=await handler(["selection"],context);
  assert.equal(selection.message,"Frozen shortlist");
  const interview=await handler(["interview","P-1","90","80","70","60","50","40"],context);
  assert.equal(interview.message,"Interview assessment assessment-1 recorded.\nFrozen shortlist");
  assert.deepEqual(calls,[{personnelId:"P-1",scores:[90,80,70,60,50,40]}]);
  assert.deepEqual(authorizations[1],["bp05.chief.selection.candidate.read","personnel:P-1","chief_succession"]);
  assert.deepEqual(authorizations[2],["bp05.chief.selection.candidate.read","personnel:P-2","chief_succession"]);
  assert.deepEqual(authorizations[6],["bp05.chief.selection.assess","chief-selection:current","chief_succession_assessment"]);
  assert.deepEqual(authorizations[7],["bp05.chief.selection.candidate.read","personnel:P-1","chief_succession_assessment"]);
  assert.equal((await handler(["appoint"],context)).message,"Chief appointment service is not connected.");
});
