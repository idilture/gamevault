\set ON_ERROR_STOP off
\set QUIET on
\set VERBOSITY default
\set SHOW_CONTEXT never
\pset pager off
\pset null '-'
SET client_min_messages = warning;
SET search_path = gamevault;
\unset uid
\unset pid
\unset aid
\unset hidden
\set ctx ''
\set ctx2 ''
\set cancel false

\echo ''
\echo '=============================================='
\echo '   GameVault - a Steam-like game store'
\echo '=============================================='
\echo '  1) Log in'
\echo '  2) Sign up'
\echo '  0) Exit'
\prompt 'Choice: ' m
SELECT :'m' = '1' AS m1, :'m' = '2' AS m2, :'m' = '0' AS m0 \gset

\if :m1
    \echo ''
    \echo '  1) Player   2) Publisher   3) Admin'
    \prompt 'Role: ' role
    SELECT :'role' = '1' AS r1, :'role' = '2' AS r2, :'role' = '3' AS r3, :'role' IN ('1', '2', '3') AS role_ok \gset
    \if :role_ok
        \if :r1
            \prompt 'Username: ' login
        \elif :r2
            \prompt 'Publisher name: ' login
        \else
            \prompt 'Email: ' login
        \endif
        \! stty -echo 2>/dev/null
        \prompt 'Password: ' pw
        \! stty echo 2>/dev/null
        \echo ''
        \if :r1
            SELECT login_user(:'login', :'pw') AS uid \gset
        \elif :r2
            SELECT login_publisher(:'login', :'pw') AS pid \gset
        \else
            SELECT login_admin(:'login', :'pw') AS aid \gset
        \endif
        \unset pw

        \if :{?uid}
            \set ctx :uid
            \ir player.sql
        \elif :{?pid}
            \set ctx :pid
            \ir publisher.sql
        \elif :{?aid}
            \ir admin.sql
        \else
            \ir show_error.sql
            \ir menu.sql
        \endif
    \else
        \echo '  !  Invalid role, enter 1, 2 or 3.'
        \ir menu.sql
    \endif
\elif :m2
    \echo '  (Leave a question empty and press Enter to cancel sign-up.)'
    \set field username
    \set label 'Username: '
    \ir ask.sql
    \set nu :val
    \set field email
    \set label 'Email: '
    \ir ask.sql
    \set ne :val
    \set field birth_date
    \set label 'Birth date (dd.mm.yyyy): '
    \ir ask.sql
    \set nb :val
    \if :cancel
    \else
        SELECT to_char(parse_birth_date(:'nb'), 'DD.MM.YYYY') AS nb_show \gset
        \echo '  Birth date:' :nb_show
    \endif
    \set field country
    \set label 'Country code (TR, US..., optional): '
    \ir ask.sql
    \set nc :val
    \ir new_password.sql
    \if :cancel
        \ir menu.sql
    \else
        SELECT sign_up(btrim(:'nu'), btrim(:'ne'), parse_birth_date(:'nb'), upper(nullif(btrim(:'nc'), '')), :'pw') AS uid \gset
        \unset pw
        \if :{?uid}
            \echo 'Your account is ready, welcome!'
            \set ctx :uid
            \ir player.sql
        \else
            \ir show_error.sql
            \ir menu.sql
        \endif
    \endif
\elif :m0
    \echo 'Goodbye!'
\else
    \echo '  !  Invalid choice, enter 1, 2 or 0.'
    \ir menu.sql
\endif
