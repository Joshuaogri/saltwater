# BP07 recovered source proposals

This directory preserves the 24 BP07 SQL proposal files from historical source commit
`1f2598ead5ea9841ddb850ee626d7e6d49c3c131`. They are archived as **source evidence only** and are deliberately
not named as executable migrations. The current production branch did not contain
these files, and the historical files are not safe to replay directly.

## Production integration findings

The live Neon production database has BP05 and BP06 structures, including the
500-person BP06 cohort, but currently has no BP07 career tables or migration ledger.
It also lacks several historical cross-domain prerequisites used by these proposals:
`sw_auth`, `sw_player`, `sw_governance`, BP08 unit/resource tables, and BP42
permission infrastructure. BP05 chief-term/succession tables are also absent.

The historical proposals additionally assume a career-episode foundation that
was created in legacy global migration 0043. That migration is not part of the
current production migration lineage. The legacy global migration sequence must
not be replayed wholesale.

## Required integration work

1. Define a BP07-owned career-episode foundation compatible with the installed
   BP06 personnel/service contract and current BP05 rank/post definitions.
2. Add a BP07-owned checksum ledger and guarded migration runner; do not write
   to the legacy global migration ledger.
3. Adapt the recovered career, rank, post, transfer, acting, retirement,
   probation and service-credit logic to the current schema and owner contracts.
4. Integrate promotion-board decisions with BP30 governance authority and BP42
   confidential-record access only after those owner interfaces are installed
   and verified. Do not substitute free-form authority strings for live grants.
5. Integrate chief succession through BP05's owner-controlled chief-term
   lifecycle; do not create duplicate BP07 chief records.
6. Validate the full stream and 500-person career materialisation on disposable
   PostgreSQL before any production write.
7. Apply to Neon only after preflight confirms exact checksums, expected database
   baseline, target database, growth ceiling and approval reference.

## Historical source inventory

The source proposal names are retained unchanged. Their original order is not
necessarily a valid execution order; dependency ordering must be established
during adaptation. No source file in this directory is executable by the BP06
migration runner or any production workflow.
