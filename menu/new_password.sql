\set hidden
\set field password
\set label 'Password (at least 6 characters): '
\ir ask.sql
\unset hidden
\if :cancel
\else
    \set pw :val
    \unset val
    \! stty -echo 2>/dev/null
    \prompt 'Repeat password: ' pw2
    \! stty echo 2>/dev/null
    \echo ''
    SELECT :'pw' = :'pw2' AS same \gset
    \unset pw2
    \if :same
    \else
        \echo '  !  Passwords do not match, try again.'
        \ir new_password.sql
    \endif
\endif
