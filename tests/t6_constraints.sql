\set ON_ERROR_STOP on
\set QUIET on
\pset pager off
SET search_path = gamevault;
BEGIN;

CREATE FUNCTION pg_temp.try(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE p_sql;
    RETURN 'OK (beklenmedik!)';
EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE || ': ' || SQLERRM;
END $$;

SELECT register_user('t6_a_' || to_char(clock_timestamp(), 'HH24MISSUS'), 't6a' || to_char(clock_timestamp(), 'HH24MISSUS') || '@t.test', DATE '1990-01-01', 'TR') AS ua \gset
SELECT register_user('t6_b_' || to_char(clock_timestamp(), 'HH24MISSUS'), 't6b' || to_char(clock_timestamp(), 'HH24MISSUS') || '@t.test', DATE '1990-01-01', 'TR') AS ub \gset
SELECT product_id AS g, publisher_id AS pub FROM product
 WHERE product_type = 'game' AND current_price(product_id) > 0 ORDER BY current_price(product_id), product_id LIMIT 1 \gset
SELECT top_up(:ua, 1000), add_to_cart(:ua, :g), checkout(:ua) AS o \gset
SELECT generate_keys(:pub, :g, 1) AS k \gset
SELECT redeem_key(:ub, :'k') AS kl \gset

\set QUIET off
\echo '== 1) İkinci aktif lisans =='
SELECT pg_temp.try(format('SELECT add_to_cart(%s, %s)', :ua, :g)) AS api_second_license;
SELECT pg_temp.try(format('INSERT INTO license (user_id, product_id, order_id, line_no) VALUES (%s, %s, %s, 1)', :ua, :g, :o)) AS direct_second_license;

\echo '== 2) Kullanılmış anahtar =='
SELECT pg_temp.try(format('SELECT redeem_key(%s, %L)', :ua, :'k')) AS api_reused_key;
SELECT pg_temp.try(format('INSERT INTO license (user_id, product_id, key_code) VALUES (%s, %s, %L)', :ua, :g, :'k')) AS direct_reused_key;

\echo '== 3) Lisanssız inceleme =='
SELECT register_user('t6_c_' || to_char(clock_timestamp(), 'HH24MISSUS'), 't6c' || to_char(clock_timestamp(), 'HH24MISSUS') || '@t.test', DATE '1990-01-01', 'TR') AS uc \gset
SELECT pg_temp.try(format('SELECT write_review(%s, %s, true, ''nice'')', :uc, :g)) AS api_review_without_license;
UPDATE license SET status = 'revoked' WHERE license_id = :kl; -- ub'nin lisansı geri alındı (test)
SELECT pg_temp.try(format('INSERT INTO review (license_id, recommended) VALUES (%s, true)', :kl)) AS direct_review_revoked_license;

ROLLBACK;
