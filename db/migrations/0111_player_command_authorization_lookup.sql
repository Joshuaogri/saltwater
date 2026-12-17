-- Saltwater migration 0111: player command authorization lookup compatibility marker.
--
-- The canonical sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)
-- reader is established by migration 0072 with the BP42 ten-column return
-- contract and SECURITY DEFINER privilege boundary. Do not redefine it here:
-- changing its OUT parameters or security mode would weaken/conflict with BP42.
--
-- Player command authorization uses that canonical reader; this migration is
-- retained as a ledgered compatibility point for the player-command rollout.

BEGIN;
COMMIT;
