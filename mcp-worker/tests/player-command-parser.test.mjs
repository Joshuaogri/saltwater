import test from "node:test";
import assert from "node:assert/strict";
import {
  tokenizePlayerCommand, isExactHiddenTruthRevealTrigger, lexPlayerCommand,
  hasCanonicalPlayerCommandForm, validatePlayerCommandArguments
} from "../.test-build/src/player-command-parser.js";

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
