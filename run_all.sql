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
\i sql/24_api_auth.sql
\i sql/25_api_menu.sql

\echo '>> View, rapor ve güvenlik'
\i sql/30_views.sql
\i sql/31_reports.sql
\i sql/40_security.sql

\echo '>> Dataset: katalog CSV'
\i sql/50_load_catalog.sql

\if :{?noseed}
    \echo '>> Kullanıcı ve hareket verisi atlandı (noseed)'
\else
    \echo '>> Dataset: kullanıcı ve hareket verisi (birkaç dakika sürer)'
    \timing on
    \i sql/51_generate.sql
    \timing off
\endif

\echo '>> Kurulum tamam. Defter kontrolü (ikisi de 0 olmalı):'
SELECT (SELECT count(*) FROM gamevault.v_ledger_check) AS ledger_mismatches,
       (SELECT count(*) FROM gamevault.v_transfer_check) AS transfer_mismatches;
