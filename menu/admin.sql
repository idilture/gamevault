\echo ''
\echo '---------------- Admin menu ----------------'
\echo '  1) Pending refund requests    6) Pay a publisher'
\echo '  2) Approve refund             7) Ledger check (T4)'
\echo '  3) Reject refund              8) Refresh and show reports'
\echo '  4) Ban user                   9) Wallets (highest balances)'
\echo '  5) Unban user                 0) Log out'
\set cancel false
\set ctx2 ''
\echo '  (Leave a question empty and press Enter to cancel.)'
\prompt 'Choice: ' c
SELECT :'c' = '0' AS back, :'c' = '1' AS c1, :'c' = '2' AS c2, :'c' = '3' AS c3, :'c' = '4' AS c4,
       :'c' = '5' AS c5, :'c' = '6' AS c6, :'c' = '7' AS c7, :'c' = '8' AS c8, :'c' = '9' AS c9 \gset

\if :c1
    SELECT * FROM v_refund_queue ORDER BY refund_id;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'There are no pending refund requests.'
    \else
        \echo 'An empty check_result means the request meets the rules; otherwise it shows the reason.'
    \endif
\elif :c2
    \set field refund
    \set label 'refund_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT approve_refund(:'aid'::bigint, :'val'::bigint) AS tx \gset
        \if :ERROR
        \else
            SELECT u.username AS who, ol.unit_price AS amount
              FROM refund_req r JOIN order_line ol USING (order_id, line_no) JOIN orders o USING (order_id)
              JOIN app_user u ON u.user_id = o.user_id
             WHERE r.refund_id = :'val'::bigint \gset
            \echo 'Refund approved:' :amount 'TL returned to' :who 'and the license was revoked.'
        \endif
    \endif
\elif :c3
    \set field refund
    \set label 'refund_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT reject_refund(:'aid'::bigint, :'val'::bigint) AS done \gset
        \if :ERROR
        \else
            \echo 'Refund request rejected, the user keeps the license.'
        \endif
    \endif
\elif :c4
    \set field ban_user
    \set label 'user_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT ban_user(:'aid'::bigint, :'val'::bigint) AS cancelled \gset
        \if :ERROR
        \else
            SELECT username AS who FROM app_user WHERE user_id = :'val'::bigint \gset
            \echo :who 'was banned,' :cancelled 'active listings were cancelled.'
        \endif
    \endif
\elif :c5
    \set field unban_user
    \set label 'user_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT unban_user(:'aid'::bigint, :'val'::bigint) AS done \gset
        \if :ERROR
        \else
            SELECT username AS who FROM app_user WHERE user_id = :'val'::bigint \gset
            \echo :who 'was unbanned.'
        \endif
    \endif
\elif :c6
    SELECT publisher_id, name, due FROM v_publisher_due WHERE due > 0 ORDER BY due DESC;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'No publisher is waiting for a payout.'
    \else
        \set field pay_publisher
        \set label 'publisher_id: '
        \ir ask.sql
        \if :cancel
        \else
            SELECT name AS who, due AS amount FROM v_publisher_due WHERE publisher_id = :'val'::bigint \gset
            SELECT pay_publisher(:'aid'::bigint, :'val'::bigint) AS tx \gset
            \if :ERROR
            \else
                \echo :amount 'TL paid to' :who
            \endif
        \endif
    \endif
\elif :c7
    SELECT (SELECT count(*) FROM v_ledger_check) AS ledger_mismatches,
           (SELECT count(*) FROM v_transfer_check) AS transfer_mismatches,
           (SELECT sum(balance) FROM wallet) AS money_in_system,
           (SELECT sum(amount) FROM wallet_tx WHERE tx_type = 'topup') AS total_topups;
    SELECT (SELECT count(*) FROM v_ledger_check) + (SELECT count(*) FROM v_transfer_check) = 0 AS ok \gset
    \if :ok
        \echo 'Ledger is consistent: every balance equals the sum of its transactions, and the money in the system equals the money topped up.'
    \else
        \echo '  !  The ledger has mismatches, check the v_ledger_check and v_transfer_check views.'
    \endif
\elif :c8
    SELECT refresh_reports() AS done \gset
    \echo 'Reports refreshed.'
    \echo 'Monthly totals (ROLLUP subtotals):'
    SELECT month, revenue, lines_sold FROM mv_sales_by_month
     WHERE publisher IS NULL AND product_type IS NULL ORDER BY month NULLS LAST;
    \echo 'Totals by country (CUBE):'
    SELECT country, revenue FROM mv_sales_cube WHERE tag IS NULL ORDER BY revenue DESC LIMIT 10;
\elif :c9
    SELECT wallet_id, owner_kind, owner_name, balance FROM v_wallet ORDER BY balance DESC LIMIT 15;
\elif :back
\else
    \echo '  !  Invalid choice, enter a number from 0 to 9.'
\endif

\if :back
    \ir menu.sql
\else
    \if :ERROR
        \ir show_error.sql
    \endif
    \prompt '(press Enter to continue)' dummy
    \ir admin.sql
\endif
