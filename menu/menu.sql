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

\echo ''
\echo '=============================================='
\echo '   GameVault - Steam benzeri oyun mağazası'
\echo '=============================================='
\echo '  1) Giriş yap'
\echo '  2) Kayıt ol'
\echo '  0) Çıkış'
\prompt 'Seçim: ' m
SELECT :'m' = '1' AS m1, :'m' = '2' AS m2 \gset

\if :m1
    \echo ''
    \echo '  1) Oyuncu   2) Yayıncı   3) Admin'
    \prompt 'Rol: ' role
    SELECT :'role' = '1' AS r1, :'role' = '2' AS r2, :'role' = '3' AS r3 \gset
    \if :r1
        \prompt 'Kullanıcı adı: ' login
    \elif :r2
        \prompt 'Yayıncı adı: ' login
    \elif :r3
        \prompt 'E-posta: ' login
    \else
        \set login ''
    \endif
    \! stty -echo 2>/dev/null
    \prompt 'Şifre: ' pw
    \! stty echo 2>/dev/null
    \echo ''

    \if :r1
        SELECT login_user(:'login', :'pw') AS uid \gset
    \elif :r2
        SELECT login_publisher(:'login', :'pw') AS pid \gset
    \elif :r3
        SELECT login_admin(:'login', :'pw') AS aid \gset
    \endif
    \unset pw

    \if :{?uid}
        \ir player.sql
    \elif :{?pid}
        \ir publisher.sql
    \elif :{?aid}
        \ir admin.sql
    \else
        \echo 'Giriş başarısız.'
        \ir menu.sql
    \endif
\elif :m2
    \echo ''
    \prompt 'Kullanıcı adı: ' nu
    \prompt 'E-posta: ' ne
    \prompt 'Doğum tarihi (YYYY-AA-GG): ' nb
    \prompt 'Ülke kodu (TR, US...): ' nc
    \! stty -echo 2>/dev/null
    \prompt 'Şifre (en az 6 karakter): ' pw
    \echo ''
    \prompt 'Şifre tekrar: ' pw2
    \! stty echo 2>/dev/null
    \echo ''
    SELECT :'pw' = :'pw2' AS same \gset
    \if :same
        SELECT sign_up(:'nu', :'ne', nullif(:'nb', '')::date, upper(nullif(:'nc', '')), :'pw') AS uid \gset
    \else
        \echo 'Şifreler aynı değil.'
    \endif
    \unset pw
    \unset pw2
    \if :{?uid}
        \echo 'Hesabın açıldı, hoş geldin!'
        \ir player.sql
    \else
        \ir menu.sql
    \endif
\else
    \echo 'Güle güle!'
\endif
