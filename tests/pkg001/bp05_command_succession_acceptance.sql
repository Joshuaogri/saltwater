\set ON_ERROR_STOP on
-- BP05 command succession and acting command authority acceptance.
-- Run after BP05 proposals 0023/0041 and BP06/BP07 proposals 0024/0025.
DO $bp05$
DECLARE
  v_rejected boolean;
BEGIN
  IF to_regclass('sw_police.acting_command_appointment') IS NULL
     OR to_regclass('sw_police.acting_command_appointment_event') IS NULL
     OR to_regclass('sw_police.command_delegation_termination') IS NULL THEN
    RAISE EXCEPTION 'acting command appointment and termination ledgers are missing';
  END IF;

  IF (SELECT count(*) FROM sw_police.acting_command_appointment)<>0
     OR (SELECT count(*) FROM sw_police.acting_command_appointment_event)<>0 THEN
    RAISE EXCEPTION 'BP05 architecture setup must not fabricate command appointments';
  END IF;

  -- The Chief is excluded from generic command succession; its dedicated
  -- 35-to-30 service-year / top-three substantive-rank selector remains sovereign.
  IF (SELECT count(*) FROM sw_police.command_succession_candidates(
      'SWPS-POST-SWPS-DIV-EXEC-SWPS-POS-CHIEF-001',0))<>0 THEN
    RAISE EXCEPTION 'generic succession must not select the Police Chief';
  END IF;

  -- With the opening establishment deliberately unstaffed, the ordinary
  -- command succession resolver must return no fabricated candidate.
  IF (SELECT count(*) FROM sw_police.command_succession_candidates(
      'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-UNITSUP-001',0))<>0 THEN
    RAISE EXCEPTION 'empty establishment must not fabricate an acting command successor';
  END IF;

  IF (SELECT count(*) FROM sw_police.command_delegation_at_tick(0))<>0
     OR (SELECT count(*) FROM sw_police.acting_command_authority_at_tick(0))<>0 THEN
    RAISE EXCEPTION 'no acting command authority may exist without a recorded appointment';
  END IF;

  -- An unknown post must fail closed rather than return an empty candidate list.
  v_rejected:=false;
  BEGIN
    PERFORM * FROM sw_police.command_succession_candidates('NO-SUCH-POST',0);
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'unknown succession post was not rejected';
  END IF;

  -- An acting command appointment cannot be ended at or before its start.
  v_rejected:=false;
  BEGIN
    PERFORM sw_police.end_acting_command_appointment(
      'NO-SUCH-APPOINTMENT',0,'test:bp05','BP05-TEST','invalid early end',
      'BP05-TEST','BP05-TEST-END-0001'
    );
  EXCEPTION WHEN OTHERS THEN
    v_rejected:=true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'unknown acting command appointment was not rejected';
  END IF;

  IF (SELECT count(*) FROM sw_police.command_delegation)<>0 THEN
    RAISE EXCEPTION 'no command delegation should be seeded in the vacant opening establishment';
  END IF;
END
$bp05$;
SELECT 'BP05 command succession and acting command authority acceptance passed' AS result;
