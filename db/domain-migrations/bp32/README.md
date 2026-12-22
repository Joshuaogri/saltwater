# BP32 SQL source proposal archive

This directory preserves historical BP32 qualification/assessment SQL proposals. It is not an ordered BP32 production migration chain and must not be applied by filename order.

Recovered files:
- `0145_bp32_qualification_award_authority_gate.sql`
- `0146_bp32_controlled_qualification_definition_and_award.sql`
- `0147_bp32_exact_award_to_bp06_binding.sql`
- `0148_bp32_publish_award_to_bp06.sql`
- `0149_bp32_assessment_outcome_evidence_gate.sql`
- `0150_bp32_assessment_authority_gate.sql`
- `0255_bp32_opening_baseline_qualification_evidence.sql`

The 0255 proposal was recovered byte-for-byte from historical parent commit `777ad61ff589f2f9b25702c05934d281531dba91`; proposals 0145–0150 were already present in this archive. This establishes historical source recovery, not current-schema compatibility or production approval.

The proposals depend on BP30 governance decisions, BP06 qualification-reference interfaces and a reviewed qualification catalogue. BP32 focused CI currently tests Python domain behavior, not installation of this SQL chain. Reconcile dependencies, grants, writer authority, catalogue evidence and disposable PostgreSQL acceptance before production use. No BP32 production schema or qualification records are changed by this archive.
