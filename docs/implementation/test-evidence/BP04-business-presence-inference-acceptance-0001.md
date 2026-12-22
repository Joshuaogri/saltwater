# BP04 AC-F03 business presence inference acceptance

**Date:** 2026-11-28  
**Status:** PASS on PostgreSQL 16 and PostgreSQL 18.

## Reproducible validation

[Disposable PostgreSQL workflow 46176623269](https://github.com/Joshuaogri/saltwater/actions/runs/46176623269) completed successfully on both supported PostgreSQL versions. The workflow executed `tests/pkg001/bp04_business_operational_state_acceptance.sql` after applying the BP04 operational-state and lifecycle migrations.

## Acceptance result

The fixture creates seven business records with registration/address data but no operational observations. The test asserts:

- no `business_operational_event` rows were fabricated for those businesses;
- each of the seven business operational states remains `actual_operating_status='unknown'` and `actual_state_source='not_observed'`;
- registration and a linked address therefore do not prove actual operation or historical trading/presence.

The workflow also passed the existing schedule/opening/temporary-closure/capacity operational-state assertions. This is disposable test evidence only; no production Neon writes occurred.
