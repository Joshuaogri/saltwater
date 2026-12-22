\set ON_ERROR_STOP on
BEGIN;
DO $test$
DECLARE
  v text;
BEGIN
  INSERT INTO sw_governance.authority_grant(
    authority_grant_id,grantor_ref,recipient_ref,authority_code,permitted_action,
    scope_kind,scope_ref,effective_from_tick,source_decision_ref,source_ref
  ) VALUES
   ('T-BP34-BV-G','T-GOV','T-FIN','BUDGET_VERSION_APPROVAL','APPROVE_BUDGET_VERSION','BUDGET_VERSION','T-BP34-BV',0,'T-ROOT','test:bp34:approval'),
   ('T-BP34-AP-G','T-GOV','T-FIN','APPROPRIATION_APPROVAL','APPROVE_BUDGET_APPROPRIATION','BUDGET_APPROPRIATION','T-BP34-AP',0,'T-ROOT','test:bp34:approval'),
   ('T-BP34-AL-G','T-GOV','T-FIN','ALLOCATION_APPROVAL','APPROVE_BUDGET_ALLOCATION','BUDGET_ALLOCATION','T-BP34-AL',0,'T-ROOT','test:bp34:approval'),
   ('T-BP34-AL2-G','T-GOV','T-OTHER','ALLOCATION_APPROVAL','APPROVE_BUDGET_ALLOCATION','BUDGET_ALLOCATION','T-BP34-AL2',0,'T-ROOT','test:bp34:approval');

  INSERT INTO sw_governance.governance_decision(
    decision_id,decision_class,decision_status,proposer_ref,approver_ref,authority_grant_id,
    scope_kind,scope_ref,effective_tick,rationale,source_ref,idempotency_key
  ) VALUES
   ('T-BP34-BV-D','APPROVE_BUDGET_VERSION','approved','T-PROP','T-FIN','T-BP34-BV-G','BUDGET_VERSION','T-BP34-BV',0,'test','test:bp34','test:bp34:bv-decision'),
   ('T-BP34-AP-D','APPROVE_BUDGET_APPROPRIATION','approved','T-PROP','T-FIN','T-BP34-AP-G','BUDGET_APPROPRIATION','T-BP34-AP',0,'test','test:bp34','test:bp34:ap-decision'),
   ('T-BP34-AL-D','APPROVE_BUDGET_ALLOCATION','approved','T-PROP','T-FIN','T-BP34-AL-G','BUDGET_ALLOCATION','T-BP34-AL',0,'test','test:bp34','test:bp34:al-decision'),
   ('T-BP34-AL2-D','APPROVE_BUDGET_ALLOCATION','approved','T-PROP','T-OTHER','T-BP34-AL2-G','BUDGET_ALLOCATION','T-BP34-AL2',0,'test','test:bp34','test:bp34:al2-decision');

  v := sw_finance.approve_budget_version(
    'T-BP34-BV','T-INSTITUTION',97,'T-CURRENCY',10,100,
    'T-BP34-BV-D','T-FIN','test:bp34:bv-idempotency','test:bp34:bv'
  );
  IF v<>'T-BP34-BV' THEN RAISE EXCEPTION 'budget version approval failed'; END IF;
  PERFORM sw_finance.approve_budget_version(
    'T-BP34-BV','T-INSTITUTION',97,'T-CURRENCY',10,100,
    'T-BP34-BV-D','T-FIN','test:bp34:bv-idempotency','test:bp34:bv'
  );

  v := sw_finance.approve_appropriation(
    'T-BP34-AP','T-BP34-BV','POLICE_OPERATIONS',1000000,20,90,
    'T-BP34-AP-D','T-FIN','test:bp34:ap-idempotency','test:bp34:ap'
  );
  IF v<>'T-BP34-AP' THEN RAISE EXCEPTION 'appropriation approval failed'; END IF;
  PERFORM sw_finance.approve_appropriation(
    'T-BP34-AP','T-BP34-BV','POLICE_OPERATIONS',1000000,20,90,
    'T-BP34-AP-D','T-FIN','test:bp34:ap-idempotency','test:bp34:ap'
  );

  v := sw_finance.approve_allocation(
    'T-BP34-AL','T-BP34-AP','T-COST-CENTRE',700000,30,80,
    'T-BP34-AL-D','T-FIN','test:bp34:al-idempotency','test:bp34:al'
  );
  IF v<>'T-BP34-AL' THEN RAISE EXCEPTION 'allocation approval failed'; END IF;
  PERFORM sw_finance.approve_allocation(
    'T-BP34-AL','T-BP34-AP','T-COST-CENTRE',700000,30,80,
    'T-BP34-AL-D','T-FIN','test:bp34:al-idempotency','test:bp34:al'
  );

  BEGIN
    PERFORM sw_finance.approve_allocation(
      'T-BP34-AL2','T-BP34-AP','T-COST-CENTRE-2',300001,30,80,
      'T-BP34-AL2-D','T-OTHER','test:bp34:al2-idempotency','test:bp34:al2'
    );
    RAISE EXCEPTION 'allocation exceeding appropriation ceiling succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='allocation exceeding appropriation ceiling succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%exceed appropriation ceiling%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.approve_allocation(
      'T-BP34-UNAUTH','T-BP34-AP','T-COST-CENTRE-X',1,30,80,
      'T-BP34-AL-D','T-OTHER','test:bp34:unauth-idempotency','test:bp34:unauth'
    );
    RAISE EXCEPTION 'unauthorised allocation approval succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='unauthorised allocation approval succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%does not permit allocation approval%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM sw_finance.approve_appropriation(
      'T-BP34-AP-OUTSIDE','T-BP34-BV','OUTSIDE_PERIOD',100,0,110,
      'T-BP34-AP-D','T-FIN','test:bp34:outside-idempotency','test:bp34:outside'
    );
    RAISE EXCEPTION 'appropriation outside budget period succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='appropriation outside budget period succeeded' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%contained within its budget version%' THEN RAISE; END IF;
  END;

  BEGIN
    UPDATE sw_finance.allocation SET allocated_minor_units=1 WHERE allocation_ref='T-BP34-AL';
    RAISE EXCEPTION 'approved allocation allowed mutation';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='approved allocation allowed mutation' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;

  IF has_table_privilege('sw_game_command','sw_finance.budget_version','INSERT')
     OR has_table_privilege('sw_game_command','sw_finance.appropriation','INSERT')
     OR has_table_privilege('sw_game_command','sw_finance.allocation','INSERT') THEN
    RAISE EXCEPTION 'game command role can bypass controlled financial writers';
  END IF;
  IF NOT has_function_privilege('sw_game_command',
    'sw_finance.approve_allocation(text,text,text,bigint,bigint,bigint,text,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'game command role lacks controlled allocation writer';
  END IF;
END
$test$;
ROLLBACK;
