SET search_path = gamevault;
\pset pager off

\echo '== Attempt results (market_attempt) =='
SELECT c.method, a.result, count(*) AS attempts
  FROM gv_test.t2_ctx c
  JOIN market_attempt a ON a.listing_id = c.listing_id AND a.method = c.method
 GROUP BY c.method, a.result
 ORDER BY c.method, a.result;

\echo '== Listing status and ledger =='
SELECT c.method, l.listing_id, l.status, l.buyer_id,
       (SELECT count(*) FROM wallet_tx t WHERE t.listing_id = l.listing_id AND t.tx_type = 'market_purchase') AS purchase_rows,
       (SELECT sum(amount) FROM wallet_tx t WHERE t.listing_id = l.listing_id) AS transfer_sum,
       round(extract(epoch FROM (SELECT max(at) - min(at) FROM market_attempt a
                                  WHERE a.listing_id = l.listing_id)) * 1000, 1) AS span_ms
  FROM gv_test.t2_ctx c JOIN listing l ON l.listing_id = c.listing_id
 ORDER BY c.method;

\echo '== Ledger check (should be 0) =='
SELECT (SELECT count(*) FROM v_ledger_check) AS ledger_mismatches,
       (SELECT count(*) FROM v_transfer_check) AS transfer_mismatches;
