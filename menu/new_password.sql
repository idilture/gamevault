\set hidden
\set field password
\set label 'Şifre (en az 6 karakter): '
\ir ask.sql
\unset hidden
\if :cancel
\else
    \set pw :val
    \unset val
    \! stty -echo 2>/dev/null
    \prompt 'Şifre tekrar: ' pw2
    \! stty echo 2>/dev/null
    \echo ''
    SELECT :'pw' = :'pw2' AS same \gset
    \unset pw2
    \if :same
    \else
        \echo '  !  Şifreler aynı değil, tekrar yaz.'
        \ir new_password.sql
    \endif
\endif
