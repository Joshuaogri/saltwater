# BP11 historical SQL recovery staging

**Status: RECOVERED FOR RECONCILIATION — NOT AN APPLYABLE MIGRATION CHAIN.**

These 16 files are verbatim historical BP11 proposal sources recovered from commit
`3c3130523b2c5653fb4912e861e8e42391267114` and renumbered locally only to make
the source set easy to inspect. Their filenames do **not** establish a valid
fresh-schema migration order, ownership, compatibility, or production readiness.

Do not apply this directory directly to Neon.

## Known unresolved owner and dependency boundaries

- BP11 communications records belong under a dedicated `sw_comms_owner` role
  and `sw_comms` schema. That role/schema do not yet exist in production.
- BP04 interagency service registry belongs to BP04/`sw_property_owner`, not
  BP11 or `sw_police_owner`.
- BP09 console, channel, recipient and fallback registries belong to
  BP09/`sw_police_owner`.
- BP08 owns unit assignment and deployment; BP10 owns field execution.
  Historical dispatch proposals alter these owners' objects and must be
  separated into owner-specific additive migrations.
- BP12 incident master and BP38/BP39 retention/records interfaces are not
  installed in the current production database. Their dependent BP11 features
  must remain gated until their authoritative owners exist.
- BP35 event execution, BP37 tick control and BP42 security remain authoritative.

## Recovery source set

The numbered SQL files are preserved as source evidence. The corresponding
runtime modules and COM-001–COM-120 acceptance tests remain in `runtime/`,
`tests/pkg001/` and `docs/implementation/`.

A separate fresh-schema migration chain, owner grants, migration runner,
disposable acceptance workflow and production preflight are required before
any production application. No operational records are included or authorised
by this source recovery.
