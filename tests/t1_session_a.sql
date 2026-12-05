\set QUIET on
SET search_path = gamevault;
SELECT val AS listing FROM gv_test.ctx WHERE name = 't1_listing' \gset
SELECT val AS buyer FROM gv_test.ctx WHERE name = 't1_buyer_a' \gset
\set QUIET off
\echo [A] başlıyor, ilan :listing alıcı :buyer
SELECT clock_timestamp()::time AS a_begin;
BEGIN;
SELECT buy_listing_lock(:listing, :buyer) AS a_transfer_id;
\echo [A] ilan ve cüzdanlar kilitli; 5 saniye bekleniyor...
SELECT pg_sleep(5);
COMMIT;
SELECT clock_timestamp()::time AS a_commit;
SELECT listing_id, status, buyer_id, sold_at FROM listing WHERE listing_id = :listing;
