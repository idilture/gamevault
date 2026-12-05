\set ON_ERROR_STOP off
\set QUIET on
\set VERBOSITY verbose
\set SHOW_CONTEXT never
\pset pager off
\pset null '-'
SET client_min_messages = warning;
SET search_path = gamevault;

\echo ''
\echo '=============================================='
\echo '   GameVault — Steam benzeri oyun mağazası'
\echo '=============================================='
\echo '  1) Oyuncu'
\echo '  2) Yayıncı'
\echo '  3) Admin'
\echo '  0) Çıkış'
\prompt 'Rol seçin: ' role

SELECT :'role' = '1' AS r1, :'role' = '2' AS r2, :'role' = '3' AS r3 \gset

\if :r1
    \echo ''
    \echo 'Örnek oyuncular:'
    SELECT user_id, username, age, country, balance FROM v_user WHERE status = 'active' ORDER BY user_id LIMIT 5;
    \prompt 'Oyuncu user_id: ' uid
    SELECT username AS uname FROM app_user WHERE user_id = nullif(:'uid', '')::bigint \gset
    \ir player.sql
\elif :r2
    \echo ''
    \echo 'Yayıncılar:'
    SELECT publisher_id, name, net_sales, due FROM v_publisher_due ORDER BY publisher_id LIMIT 10;
    \prompt 'Yayıncı company_id: ' pid
    \ir publisher.sql
\elif :r3
    \echo ''
    SELECT admin_id, name, admin_level FROM admin ORDER BY admin_id;
    \prompt 'Admin admin_id: ' aid
    \ir admin.sql
\else
    \echo 'Güle güle!'
\endif
