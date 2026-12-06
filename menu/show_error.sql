SELECT error_text(:'LAST_ERROR_SQLSTATE', :'LAST_ERROR_MESSAGE') AS err \gset
\echo '  Error:' :err
