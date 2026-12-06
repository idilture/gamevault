\set QUIET on
SET search_path = gamevault;
SELECT val AS listing FROM gv_test.ctx WHERE name = 't3_listing_1' \gset
SELECT val AS buyer FROM gv_test.ctx WHERE name = 't3_buyer' \gset
\set QUIET off
SELECT balance AS a_balance_before FROM wallet WHERE user_id = :buyer;
BEGIN;
SELECT buy_listing_lock(:listing, :buyer) AS a_transfer_id;
\echo [A] spent 40 TL, waiting 5 seconds before commit...
SELECT pg_sleep(5);
COMMIT;
SELECT balance AS a_balance_after FROM wallet WHERE user_id = :buyer;
