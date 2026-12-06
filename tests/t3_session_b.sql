\set QUIET on
SET search_path = gamevault;
SELECT val AS listing FROM gv_test.ctx WHERE name = 't3_listing_2' \gset
SELECT val AS buyer FROM gv_test.ctx WHERE name = 't3_buyer' \gset
\set QUIET off
\set VERBOSITY verbose
\set SHOW_CONTEXT never
BEGIN;
SELECT buy_listing_lock(:listing, :buyer) AS b_transfer_id;
ROLLBACK;
\echo [B] final state:
SELECT balance AS final_balance FROM wallet WHERE user_id = :buyer;
SELECT listing_id, status FROM listing
 WHERE listing_id IN (SELECT val FROM gv_test.ctx WHERE name LIKE 't3_listing_%') ORDER BY listing_id;
