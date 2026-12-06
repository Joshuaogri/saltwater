\set ON_ERROR_STOP on
\echo 'BP10 consolidated gate: field activity, handover, reports, coverage variance and BP08/BP11/BP12 interfaces'
\ir bp10_field_activity_acceptance.sql
\ir bp10_patrol_lifecycle_acceptance.sql
\ir bp10_accepted_field_activity_handover_acceptance.sql
\ir bp10_director_handover_acceptance.sql
\ir bp10_patrol_coverage_evidence_acceptance.sql
\ir bp10_access_node_connector_acceptance.sql
\ir bp10_field_reports_acceptance.sql
\echo 'BP10 consolidated SQL acceptance completed'
