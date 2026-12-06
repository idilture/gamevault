\set ON_ERROR_STOP on
\set QUIET on
\pset pager off
SET search_path = gamevault;
BEGIN;

CREATE FUNCTION pg_temp.try(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE p_sql;
    RETURN 'OK';
EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE || ': ' || SQLERRM;
END $$;

SELECT register_user('t5_user_' || to_char(clock_timestamp(), 'HH24MISSUS'),
                     't5' || to_char(clock_timestamp(), 'HH24MISSUS') || '@t.test', DATE '1990-01-01', 'TR') AS u \gset
SELECT top_up(:u, 1000) \gset
SELECT array_agg(product_id ORDER BY product_id) AS games
  FROM (SELECT product_id FROM product
         WHERE product_type = 'game' AND current_price(product_id) > 0
         ORDER BY current_price(product_id), product_id LIMIT 3) g \gset
SELECT (:'games'::bigint[])[1] AS ga, (:'games'::bigint[])[2] AS gb, (:'games'::bigint[])[3] AS gc \gset
SELECT add_to_cart(:u, :ga), checkout(:u) AS oa \gset
SELECT add_to_cart(:u, :gb), checkout(:u) AS ob \gset
SELECT add_to_cart(:u, :gc), checkout(:u) AS oc \gset

UPDATE orders SET created_at = now() - interval '15 days' WHERE order_id = :oa;
INSERT INTO play_session (license_id, started_at, ended_at)
VALUES (active_license(:u, :gb), now() - interval '4 hours', now() - interval '1 hour');

\set QUIET off
\echo '== Before =='
SELECT balance AS balance_before FROM wallet WHERE user_id = :u;
SELECT product_id, status, (SELECT playtime_min FROM v_license_playtime v WHERE v.license_id = l.license_id) AS playtime_min
  FROM license l WHERE user_id = :u ORDER BY product_id;

\echo '== (a) order from 15 days ago =='
SELECT pg_temp.try(format('SELECT request_refund(%s, %s, 1::smallint)', :u, :oa)) AS result_a;
\echo '== (b) game played for 3 hours =='
SELECT pg_temp.try(format('SELECT request_refund(%s, %s, 1::smallint)', :u, :ob)) AS result_b;

\echo '== after (a)/(b): balance and licenses unchanged =='
SELECT balance AS balance_after_rejected FROM wallet WHERE user_id = :u;
SELECT (SELECT count(*) FROM license WHERE user_id = :u AND status = 'active') AS active_licenses,
       (SELECT count(*) FROM refund_req WHERE order_id IN (:oa, :ob, :oc)) AS refund_requests;

\echo '== (c) valid refund: request + admin approval =='
SELECT request_refund(:u, :oc, 1::smallint) AS refund_id \gset
SELECT approve_refund((SELECT min(admin_id) FROM admin), :refund_id) AS refund_transfer;
SELECT balance AS balance_after_refund, (SELECT unit_price FROM order_line WHERE order_id = :oc) AS refunded_amount
  FROM wallet WHERE user_id = :u;
SELECT product_id, status FROM license WHERE user_id = :u ORDER BY product_id;
SELECT order_id, status FROM orders WHERE order_id IN (:oa, :ob, :oc) ORDER BY order_id;
SELECT (SELECT count(*) FROM v_ledger_check) AS ledger_mismatches;

ROLLBACK;
