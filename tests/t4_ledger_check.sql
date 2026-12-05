SET search_path = gamevault;
\pset pager off

SELECT (SELECT count(*) FROM wallet) AS wallets,
       (SELECT count(*) FROM wallet_tx) AS ledger_rows,
       (SELECT count(DISTINCT transfer_id) FROM wallet_tx) AS transfers,
       (SELECT count(*) FROM v_ledger_check) AS ledger_mismatches,
       (SELECT count(*) FROM v_transfer_check) AS transfer_mismatches;

\echo '== Para korunumu: tüm bakiyeler toplamı = tüm top-up''lar toplamı =='
SELECT (SELECT sum(balance) FROM wallet) AS sum_of_balances,
       (SELECT sum(amount) FROM wallet_tx WHERE tx_type = 'topup') AS sum_of_topups,
       (SELECT sum(balance) FROM wallet) = (SELECT sum(amount) FROM wallet_tx WHERE tx_type = 'topup') AS conserved;

\echo '== Cüzdan türüne göre bakiye =='
SELECT owner_kind, count(*) AS wallets, sum(balance) AS total_balance, min(balance) AS min_balance
  FROM wallet GROUP BY owner_kind ORDER BY owner_kind;

\echo '== İşlem türlerine göre defter =='
SELECT tx_type, count(*) AS rows, sum(amount) AS total
  FROM wallet_tx GROUP BY tx_type ORDER BY tx_type;
