\set QUIET on
SET search_path = gamevault;
SELECT val AS listing FROM gv_test.ctx WHERE name = 't1_listing' \gset
SELECT val AS buyer FROM gv_test.ctx WHERE name = 't1_buyer_a' \gset
\set QUIET off
\echo [A] starting, listing :listing buyer :buyer
SELECT clock_timestamp()::time AS a_begin;
BEGIN;
SELECT buy_listing_lock(:listing, :buyer) AS a_transfer_id;
\echo [A] listing and wallets locked; waiting 5 seconds...
SELECT pg_sleep(5);
COMMIT;
SELECT clock_timestamp()::time AS a_commit;
SELECT listing_id, status, buyer_id, sold_at FROM listing WHERE listing_id = :listing;
