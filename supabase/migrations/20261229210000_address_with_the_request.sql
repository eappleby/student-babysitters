-- The address of a booking is given with the request and is not changed after it. See ADR 62.
drop function sbs_set_sit(text, jsonb);
