\pset pager off
SET client_min_messages = notice;
\set VERBOSITY terse
BEGIN;
SET search_path = gamevault;
SELECT min(user_id) AS uid FROM app_user WHERE status = 'active' \gset
SELECT set_config('gv.uid', :'uid', false) AS test_user;
SET ROLE demo_player;
SELECT current_user;

DO $$
DECLARE
    v_tests text[][] := ARRAY[
        ['INSERT INTO gamevault.license (user_id, product_id, key_code) VALUES (1, 1, ''AAAAA-AAAAA-AAAAA'')', 'tabloya doğrudan INSERT'],
        ['UPDATE gamevault.wallet SET balance = 999999 WHERE wallet_id = 2', 'wallet.balance UPDATE'],
        ['SELECT count(*) FROM gamevault.wallet_tx', 'wallet_tx okuma'],
        ['SELECT password_hash FROM gamevault.app_user LIMIT 1', 'şifre özeti okuma'],
        ['SELECT gamevault.post_tx(1, 2, 100, ''topup'')', 'yardımcı fonksiyon post_tx'],
        ['SELECT count(*) FROM gamevault.v_store', 'v_store okuma'],
        ['SELECT gamevault.top_up(' || current_setting('gv.uid') || ', 10)', 'top_up API']];
    i int;
BEGIN
    FOR i IN 1 .. array_length(v_tests, 1) LOOP
        BEGIN
            EXECUTE v_tests[i][1];
            RAISE NOTICE '% : İZİN VERİLDİ', rpad(v_tests[i][2], 28);
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE '% : REDDEDİLDİ (% %)', rpad(v_tests[i][2], 28), SQLSTATE, SQLERRM;
        END;
    END LOOP;
END $$;

RESET ROLE;
ROLLBACK;
