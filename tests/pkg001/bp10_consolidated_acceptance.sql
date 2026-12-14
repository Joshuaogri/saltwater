\set ON_ERROR_STOP on
\echo 'BP10 consolidated gate: final read-only schema/contract acceptance after the one-shot BP10/BP11/BP12 end-to-end fixture'
\echo 'The stateful bp10_field_activity_acceptance.sql ran once earlier in this workflow and is not replayed after BP07 concurrency fixtures.'
\ir bp10_patrol_lifecycle_acceptance.sql
\ir bp10_accepted_field_activity_handover_acceptance.sql
\ir bp10_director_handover_acceptance.sql
\ir bp10_patrol_coverage_evidence_acceptance.sql
\ir bp10_access_node_connector_acceptance.sql
\ir bp10_field_reports_acceptance.sql
\ir bp10_external_handoff_acceptance.sql
\echo 'BP10 consolidated SQL acceptance completed'
