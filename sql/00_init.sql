DROP SCHEMA IF EXISTS gamevault CASCADE;
CREATE SCHEMA gamevault;

CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA public;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;

SET search_path = gamevault, public;

CREATE TABLE settings (
    key text PRIMARY KEY,
    value numeric NOT NULL
);

INSERT INTO settings (key, value) VALUES
    ('platform_cut_pct', 30),
    ('refund_max_days', 14),
    ('refund_max_playtime_min', 120),
    ('market_min_price', 0.03),
    ('topup_max', 1000);

CREATE FUNCTION setting(p_key text) RETURNS numeric
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v numeric;
BEGIN
    SELECT value INTO v FROM gamevault.settings WHERE key = p_key;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'unknown setting %', p_key;
    END IF;
    RETURN v;
END $$;

CREATE SEQUENCE transfer_seq;
