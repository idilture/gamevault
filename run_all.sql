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
\i sql/05_wallet.sql
\i sql/06_indexes.sql

\echo '>> Yardımcılar ve trigger''lar'
\i sql/10_helpers.sql
\i sql/11_triggers.sql

\echo '>> API'
\i sql/20_api_player.sql
\i sql/21_api_market.sql
\i sql/22_api_publisher.sql
\i sql/23_api_admin.sql

\echo '>> View, rapor ve güvenlik'
\i sql/30_views.sql
\i sql/31_reports.sql
\i sql/40_security.sql

\echo '>> Kurulum tamam'
