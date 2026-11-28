# BP04 AC-G01 duplicate business candidate review evidence

**Date:** 2026-11-28  
**Result:** 26 tests passed.

[BP04 business registry audit workflow 46176842709](https://github.com/Joshuaogri/saltwater/actions/runs/46176842709) completed successfully. The test suite includes `test_duplicate_name_candidates_are_flagged_without_automatic_merge` and `test_duplicate_candidate_threshold_rejects_invalid_values`.

The new detector reports exact-normalized-name and high-similarity pairs as review candidates, identifies the matched names and reason, and explicitly returns `requires_review=true`, `auto_merge=false`, `records_merged=0`, `automatic_merge_performed=false`, and `source_records_changed=false`. The regression test also compares the input registry before and after to prove it was not mutated.

Scope remains deliberately limited: this is business-name candidate detection, not a completed organisation-wide or all-register duplicate-review system. AC-G01 therefore remains PARTIAL.
