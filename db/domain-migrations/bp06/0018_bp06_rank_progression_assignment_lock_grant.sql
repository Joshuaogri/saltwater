-- BP06 owns the controlled rank-progression writer and its narrowly scoped career-table ACL.
-- The SECURITY DEFINER writer locks and reconciles the current rank row, so its owner
-- requires UPDATE on career_rank_assignment in addition to the existing SELECT grant.
BEGIN;
GRANT UPDATE ON TABLE sw_police.career_rank_assignment TO sw_police_personnel_owner;
COMMIT;
