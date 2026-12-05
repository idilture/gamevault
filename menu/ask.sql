\if :cancel
\else
    \if :{?hidden}
        \! stty -echo 2>/dev/null
    \endif
    \prompt :label val
    \if :{?hidden}
        \! stty echo 2>/dev/null
        \echo ''
    \endif
    SELECT btrim(:'val') = '' AND input_problem(:'field', '') IS NOT NULL AS cancel \gset
    \if :cancel
        \echo '  Vazgeçildi.'
    \else
        SELECT input_problem(:'field', :'val', nullif(:'ctx', '')::bigint) AS problem \gset
        \if :{?problem}
            \echo '  ! ' :problem
            \ir ask.sql
        \endif
    \endif
\endif
