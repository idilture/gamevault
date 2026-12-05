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
\set cancel false

\echo ''
\echo '=============================================='
\echo '   GameVault - Steam benzeri oyun mağazası'
\echo '=============================================='
\echo '  1) Giriş yap'
\echo '  2) Kayıt ol'
\echo '  0) Çıkış'
\prompt 'Seçim: ' m
SELECT :'m' = '1' AS m1, :'m' = '2' AS m2, :'m' = '0' AS m0 \gset

\if :m1
    \echo ''
    \echo '  1) Oyuncu   2) Yayıncı   3) Admin'
    \prompt 'Rol: ' role
    SELECT :'role' = '1' AS r1, :'role' = '2' AS r2, :'role' = '3' AS r3, :'role' IN ('1', '2', '3') AS role_ok \gset
    \if :role_ok
        \if :r1
            \prompt 'Kullanıcı adı: ' login
        \elif :r2
            \prompt 'Yayıncı adı: ' login
        \else
            \prompt 'E-posta: ' login
        \endif
        \! stty -echo 2>/dev/null
        \prompt 'Şifre: ' pw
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
        \echo '  !  Geçersiz rol, 1, 2 ya da 3 yaz.'
        \ir menu.sql
    \endif
\elif :m2
    \echo '  (Bir soruyu boş bırakıp Enter''a basarsan kayıttan vazgeçersin.)'
    \set field username
    \set label 'Kullanıcı adı: '
    \ir ask.sql
    \set nu :val
    \set field email
    \set label 'E-posta: '
    \ir ask.sql
    \set ne :val
    \set field birth_date
    \set label 'Doğum tarihi (YYYY-AA-GG): '
    \ir ask.sql
    \set nb :val
    \set field country
    \set label 'Ülke kodu (TR, US..., boş bırakılabilir): '
    \ir ask.sql
    \set nc :val
    \ir new_password.sql
    \if :cancel
        \ir menu.sql
    \else
        SELECT sign_up(btrim(:'nu'), btrim(:'ne'), :'nb'::date, upper(nullif(btrim(:'nc'), '')), :'pw') AS uid \gset
        \unset pw
        \if :{?uid}
            \echo 'Hesabın açıldı, hoş geldin!'
            \set ctx :uid
            \ir player.sql
        \else
            \ir show_error.sql
            \ir menu.sql
        \endif
    \endif
\elif :m0
    \echo 'Güle güle!'
\else
    \echo '  !  Geçersiz seçim, 1, 2 ya da 0 yaz.'
    \ir menu.sql
\endif
