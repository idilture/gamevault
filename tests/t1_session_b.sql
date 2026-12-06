\set QUIET on
SET search_path = gamevault;
SELECT val AS listing FROM gv_test.ctx WHERE name = 't1_listing' \gset
SELECT val AS buyer FROM gv_test.ctx WHERE name = 't1_buyer_b' \gset
\set QUIET off
\set VERBOSITY verbose
\set SHOW_CONTEXT never
\echo [B] starting, listing :listing buyer :buyer
SELECT clock_timestamp()::time AS b_begin;
BEGIN;
SELECT buy_listing_lock(:listing, :buyer) AS b_transfer_id;
ROLLBACK;
SELECT clock_timestamp()::time AS b_end;
\echo [B] result: the listing has a single buyer
SELECT listing_id, status, buyer_id FROM listing WHERE listing_id = :listing;
SELECT count(*) AS sale_transfers FROM wallet_tx WHERE listing_id = :listing AND tx_type = 'market_purchase';
