\echo ''
\echo '---------------- Admin menüsü ----------------'
\echo '  1) Bekleyen iade talepleri    6) Yayıncıya ödeme yap'
\echo '  2) İade onayla                7) Defter kontrolü (T4)'
\echo '  3) İade reddet                8) Raporları yenile ve göster'
\echo '  4) Kullanıcı banla            9) Cüzdanlar (en yüksek bakiyeler)'
\echo '  5) Ban kaldır                 0) Çıkış yap'
\set cancel false
\echo '  (Bir soruyu boş bırakıp Enter''a basarsan işlemden vazgeçersin.)'
\prompt 'Seçim: ' c
SELECT :'c' = '0' AS back, :'c' = '1' AS c1, :'c' = '2' AS c2, :'c' = '3' AS c3, :'c' = '4' AS c4,
       :'c' = '5' AS c5, :'c' = '6' AS c6, :'c' = '7' AS c7, :'c' = '8' AS c8, :'c' = '9' AS c9 \gset

\if :c1
    SELECT * FROM v_refund_queue ORDER BY refund_id;
\elif :c2
    \set field refund
    \set label 'refund_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT approve_refund(:'aid'::bigint, :'val'::bigint) AS transfer_id;
    \endif
\elif :c3
    \set field refund
    \set label 'refund_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT reject_refund(:'aid'::bigint, :'val'::bigint);
    \endif
\elif :c4
    \set field user
    \set label 'user_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT ban_user(:'aid'::bigint, :'val'::bigint) AS cancelled_listings;
    \endif
\elif :c5
    \set field user
    \set label 'user_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT unban_user(:'aid'::bigint, :'val'::bigint);
    \endif
\elif :c6
    SELECT publisher_id, name, due FROM v_publisher_due WHERE due > 0 ORDER BY due DESC;
    \set field publisher
    \set label 'publisher_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT pay_publisher(:'aid'::bigint, :'val'::bigint) AS transfer_id;
    \endif
\elif :c7
    SELECT (SELECT count(*) FROM v_ledger_check) AS ledger_mismatches,
           (SELECT count(*) FROM v_transfer_check) AS transfer_mismatches,
           (SELECT sum(balance) FROM wallet) AS money_in_system,
           (SELECT sum(amount) FROM wallet_tx WHERE tx_type = 'topup') AS total_topups;
\elif :c8
    SELECT refresh_reports();
    \echo 'Aylık toplamlar (ROLLUP ara toplamları):'
    SELECT month, revenue, lines_sold FROM mv_sales_by_month
     WHERE publisher IS NULL AND product_type IS NULL ORDER BY month NULLS LAST;
    \echo 'Ülke toplamları (CUBE):'
    SELECT country, revenue FROM mv_sales_cube WHERE tag IS NULL ORDER BY revenue DESC LIMIT 10;
\elif :c9
    SELECT wallet_id, owner_kind, owner_name, balance FROM v_wallet ORDER BY balance DESC LIMIT 15;
\elif :back
\else
    \echo '  !  Geçersiz seçim, 0 ile 9 arasında bir sayı yaz.'
\endif

\if :back
    \ir menu.sql
\else
    \if :ERROR
        \ir show_error.sql
    \endif
    \prompt '(devam için Enter)' dummy
    \ir admin.sql
\endif
