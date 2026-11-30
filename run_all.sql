-- GameVault'u sıfırdan kurar.
-- Kullanım:  psql -U postgres -d gamevault -f run_all.sql
\set ON_ERROR_STOP on
\set QUIET on
\pset pager off
SET client_min_messages = warning;

\echo '>> Şema'
\i sql/00_init.sql
\i sql/01_accounts.sql
\i sql/02_products.sql
\i sql/03_commerce.sql
\i sql/04_ingame.sql

\echo '>> Kurulum tamam'
