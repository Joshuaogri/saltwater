-- BP09 game roles may inspect registered assets but cannot mutate the authoritative asset ledger.
GRANT SELECT ON sw_police.resource_asset TO sw_game_command,sw_game_readonly;
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER
 ON sw_police.resource_asset FROM sw_game_command,sw_game_readonly;
