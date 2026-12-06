\set ON_ERROR_STOP on
\set QUIET on
\pset pager off
SET client_min_messages = warning;
SET search_path = gamevault;
\o /dev/null
BEGIN;

CREATE TEMP TABLE t_result (n serial, label text, pass boolean, detail text);

CREATE FUNCTION pg_temp.ok(p_label text, p_sql text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE p_sql;
        INSERT INTO t_result (label, pass, detail) VALUES (p_label, true, 'ok');
    EXCEPTION WHEN OTHERS THEN
        INSERT INTO t_result (label, pass, detail) VALUES (p_label, false, SQLSTATE || ' ' || SQLERRM);
    END;
    SET CONSTRAINTS ALL DEFERRED;
END $$;

CREATE FUNCTION pg_temp.err(p_label text, p_sql text, p_code text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_state text; v_msg text;
BEGIN
    BEGIN
        EXECUTE p_sql;
        SET CONSTRAINTS ALL IMMEDIATE;
        RAISE EXCEPTION 'no error' USING ERRCODE = 'ZZ999';
    EXCEPTION WHEN OTHERS THEN
        v_state := SQLSTATE; v_msg := SQLERRM;
    END;
    SET CONSTRAINTS ALL DEFERRED;
    INSERT INTO t_result (label, pass, detail)
    VALUES (p_label, v_state = p_code,
            CASE WHEN v_state = p_code THEN p_code || ' ' || v_msg
                 ELSE 'expected ' || p_code || ', got ' || v_state || ' ' || v_msg END);
END $$;

CREATE FUNCTION pg_temp.chk(p_label text, p_cond boolean) RETURNS void LANGUAGE sql AS $$
    INSERT INTO t_result (label, pass, detail)
    VALUES (p_label, coalesce(p_cond, false), CASE WHEN p_cond THEN 'ok' ELSE 'condition false' END)
$$;

CREATE FUNCTION pg_temp.bal(p_user bigint) RETURNS numeric LANGUAGE sql AS $$
    SELECT balance FROM gamevault.wallet WHERE user_id = p_user
$$;

SELECT create_admin('UT Admin', 'ut_admin@gv.test') AS adm \gset
SELECT create_company('UT Pub One', 'TR', true, 50, true, 10) AS pub1 \gset
SELECT create_company('UT Pub Two', 'US', false, NULL, true, 5) AS pub2 \gset
SELECT create_company('UT Dev Only', 'DE', true, 5, false) AS dev3 \gset
INSERT INTO tag (name) VALUES ('UT-Action') RETURNING tag_id AS tag1 \gset
INSERT INTO tag (name) VALUES ('UT-RPG') RETURNING tag_id AS tag2 \gset

SELECT publish_product(:pub1, 'UT Space Game', 'game', 100, current_date, 0::smallint) AS g1 \gset
SELECT publish_product(:pub1, 'UT Horror Game', 'game', 50, current_date, 18::smallint) AS g2 \gset
SELECT publish_product(:pub2, 'UT Farm Game', 'game', 30, current_date, 0::smallint) AS g3 \gset
SELECT publish_product(:pub1, 'UT Space DLC', 'dlc', 20, current_date, 0::smallint, :g1) AS d1 \gset
SELECT publish_product(:pub1, 'UT Bundle', 'bundle', 110, current_date, 0::smallint, NULL, ARRAY[:g1, :g3]::bigint[]) AS b1 \gset
SELECT add_achievement(:pub1, :g1, 'First Flight') AS a1 \gset
SELECT add_item_def(:pub1, :g1, 'Laser Sword', 'rare', true) AS def1 \gset
SELECT add_item_def(:pub1, :g1, 'Quest Badge', 'common', false) AS def2 \gset

SELECT register_user('ut_alice', 'alice@ut.test', DATE '1995-01-01', 'TR') AS u1 \gset
SELECT register_user('ut_bob', 'bob@ut.test', DATE '1990-05-05', 'US') AS u2 \gset
SELECT register_user('ut_kid', 'kid@ut.test', (current_date - interval '10 years')::date, 'TR') AS u3 \gset
SELECT register_user('ut_carl', 'carl@ut.test', DATE '1988-03-03', 'DE') AS u4 \gset

SELECT pg_temp.ok('S01 products pass commit-time checks (total, bundle≥2)', 'SET CONSTRAINTS ALL IMMEDIATE');
SELECT pg_temp.ok('S02 set_tags / set_platforms / set_developers',
    format('SELECT set_tags(%s,%s,ARRAY[%s,%s]::bigint[]), set_tags(%s,%s,ARRAY[%s]::bigint[]),
                   set_platforms(%s,%s,ARRAY[''windows'',''linux'']), set_developers(%s,%s,ARRAY[%s,%s]::bigint[])',
           :pub1, :g1, :tag1, :tag2, :pub2, :g3, :tag2, :pub1, :g1, :pub1, :g1, :pub1, :dev3));
SELECT pg_temp.err('S03 product without a subclass is rejected (TOTAL)',
    format('INSERT INTO product (title, base_price, product_type, publisher_id) VALUES (''x'', 1, ''game'', %s)', :pub1), 'GV016');
SELECT pg_temp.err('S04 dlc product cannot enter the game table (DISJOINT)',
    format('INSERT INTO game (product_id, product_type) VALUES (%s, ''game'')', :d1), '23503');
SELECT pg_temp.err('S05 bundle with one product is rejected',
    format('SELECT publish_product(%s, ''bad'', ''bundle'', 5, current_date, 0::smallint, NULL, ARRAY[%s]::bigint[])', :pub1, :g1), 'GV016');
SELECT pg_temp.err('S06 bundle inside a bundle is rejected',
    format('SELECT publish_product(%s, ''bad'', ''bundle'', 5, current_date, 0::smallint, NULL, ARRAY[%s,%s]::bigint[])', :pub1, :g1, :b1), 'GV019');
SELECT pg_temp.err('S07 DLC whose base is not a game is rejected',
    format('SELECT publish_product(%s, ''bad'', ''dlc'', 5, current_date, 0::smallint, %s)', :pub1, :d1), '23503');
SELECT pg_temp.ok('S08 discount is created (50%)',
    format('SELECT create_discount(%s, %s, 50, now() - interval ''1 day'', now() + interval ''1 day'')', :pub2, :g3));
SELECT pg_temp.chk('S09 current_price applies the discount (30 → 15)', current_price(:g3) = 15.00);
SELECT pg_temp.err('S10 overlapping discount is rejected (exclusion)',
    format('SELECT create_discount(%s, %s, 10, now(), now() + interval ''3 days'')', :pub2, :g3), '23P01');
SELECT pg_temp.err('S11 discount on another publisher''s product → GV014',
    format('SELECT create_discount(%s, %s, 10, now(), now() + interval ''3 days'')', :pub2, :g1), 'GV014');
SELECT pg_temp.chk('S12 v_bundle_price: contents 115, bundle 110, saving 5',
    (SELECT bundle_price = 115 AND sale_price = 110 AND savings = 5 FROM v_bundle_price WHERE bundle_id = :b1));

SELECT pg_temp.ok('W01 top_up 500', format('SELECT top_up(%s, 500)', :u1));
SELECT pg_temp.chk('W02 balance 500', pg_temp.bal(:u1) = 500);
SELECT pg_temp.err('W03 top_up upper limit (5000)', format('SELECT top_up(%s, 5000)', :u1), 'GV019');
SELECT pg_temp.err('W04 negative top_up', format('SELECT top_up(%s, -5)', :u1), 'GV019');
SELECT pg_temp.err('W05 direct balance UPDATE is forbidden',
    format('UPDATE wallet SET balance = 1000000 WHERE user_id = %s', :u1), 'GV015');
SELECT pg_temp.err('W06 wallet_tx DELETE is forbidden (append-only)', 'DELETE FROM wallet_tx', 'GV015');
SELECT pg_temp.err('W07 wallet_tx UPDATE is forbidden (append-only)', 'UPDATE wallet_tx SET amount = amount * 2', 'GV015');
SELECT pg_temp.err('W08 transfer that does not sum to zero is rejected (deferred)',
    format('INSERT INTO wallet_tx (transfer_id, wallet_id, amount, tx_type) VALUES (999999, user_wallet(%s), -10, ''purchase'')', :u1), 'GV015');
SELECT pg_temp.err('W09 transaction making a balance negative is rejected by CHECK',
    format('INSERT INTO wallet_tx (transfer_id, wallet_id, amount, tx_type) VALUES (999998, user_wallet(%s), -10, ''purchase''),
                                                                               (999998, platform_wallet(), 10, ''sale_income'')', :u2), '23514');
SELECT pg_temp.err('W10 a second platform wallet cannot be created', 'INSERT INTO wallet (owner_kind) VALUES (''platform'')', '23505');

SELECT pg_temp.err('C01 empty cart → GV003', format('SELECT checkout(%s)', :u1), 'GV003');
SELECT pg_temp.ok('C02 game + DLC in cart', format('SELECT add_to_cart(%s,%s), add_to_cart(%s,%s), add_to_wishlist(%s,%s)', :u1, :g1, :u1, :d1, :u1, :g1));
SELECT pg_temp.ok('C03 checkout (game and DLC in the same cart)', format('SELECT checkout(%s)', :u1));
SELECT max(order_id) AS o1 FROM orders WHERE user_id = :u1 \gset
SELECT pg_temp.chk('C04 licenses granted (g1, d1)', owns_product(:u1, :g1) AND owns_product(:u1, :d1));
SELECT pg_temp.chk('C05 balance 500 − 120 = 380', pg_temp.bal(:u1) = 380);
SELECT pg_temp.chk('C06 cart emptied, removed from wishlist',
    NOT EXISTS (SELECT 1 FROM cart_item WHERE user_id = :u1) AND NOT EXISTS (SELECT 1 FROM wishlist WHERE user_id = :u1));
SELECT pg_temp.chk('C07 v_order_total = 120', (SELECT total FROM v_order_total WHERE order_id = :o1) = 120);
SELECT pg_temp.err('C08 owned product cannot be added to cart', format('SELECT add_to_cart(%s,%s)', :u1, :g1), 'GV004');
SELECT pg_temp.err('C09 second active license (direct INSERT) is rejected',
    format('INSERT INTO license (user_id, product_id, order_id, line_no) VALUES (%s, %s, %s, 1)', :u1, :g1, :o1), '23505');
SELECT pg_temp.ok('C10 u2 top_up 10', format('SELECT top_up(%s, 10)', :u2));
SELECT pg_temp.err('C11 DLC without base game → GV013',
    format('SELECT add_to_cart(%s,%s); SELECT checkout(%s)', :u2, :d1, :u2), 'GV013');
SELECT pg_temp.err('C12 insufficient balance → GV002',
    format('SELECT add_to_cart(%s,%s); SELECT checkout(%s)', :u2, :g1, :u2), 'GV002');
SELECT pg_temp.ok('C13 u3 (age 10) top_up 100', format('SELECT top_up(%s, 100)', :u3));
SELECT pg_temp.err('C14 age rating (18+ game, age 10) → GV005',
    format('SELECT add_to_cart(%s,%s); SELECT checkout(%s)', :u3, :g2, :u3), 'GV005');
SELECT pg_temp.err('C15 DLC without license, direct INSERT → GV013 (trigger)',
    format('INSERT INTO license (user_id, product_id, order_id, line_no) VALUES (%s, %s, %s, 2)', :u3, :d1, :o1), 'GV013');

SELECT pg_temp.ok('C16 g3 into cart', format('SELECT add_to_cart(%s,%s)', :u1, :g3));
SELECT pg_temp.err('C17 gift to a non-friend → GV006', format('SELECT checkout(%s,%s)', :u1, :u2), 'GV006');
SELECT pg_temp.ok('C18 friend request (pending)', format('SELECT send_friend_request(%s,%s)', :u1, :u2));
SELECT pg_temp.ok('C19 reverse request → accepted', format('SELECT respond_friend_request(%s,%s,true)', :u2, :u1));
SELECT pg_temp.chk('C20 is_friend', is_friend(:u1, :u2) AND is_friend(:u2, :u1));
SELECT pg_temp.ok('C21 gift checkout', format('SELECT checkout(%s,%s)', :u1, :u2));
SELECT max(order_id) AS o_gift FROM orders WHERE user_id = :u1 \gset
SELECT pg_temp.chk('C22 gift went to u2, discounted price 15 stored',
    owns_product(:u2, :g3) AND NOT owns_product(:u1, :g3)
    AND (SELECT unit_price = 15 AND gift_to = :u2 FROM order_line WHERE order_id = :o_gift));
SELECT pg_temp.err('C23 gift cannot be refunded → GV008', format('SELECT request_refund(%s,%s,1::smallint)', :u1, :o_gift), 'GV008');

SELECT pg_temp.ok('C24 u2 tops up 500 and adds the bundle to cart', format('SELECT top_up(%s,500), add_to_cart(%s,%s)', :u2, :u2, :b1));
SELECT pg_temp.ok('C25 bundle checkout (g3 already owned)', format('SELECT remove_from_cart(%s,%s), checkout(%s)', :u2, :g1, :u2));
SELECT max(order_id) AS o_bundle FROM orders WHERE user_id = :u2 \gset
SELECT pg_temp.chk('C26 only the missing product (g1) from the bundle was licensed',
    (SELECT count(*) = 1 AND bool_and(product_id = :g1) FROM license WHERE order_id = :o_bundle));
SELECT pg_temp.chk('C27 u2 balance 10 + 500 − 110 = 400', pg_temp.bal(:u2) = 400);
SELECT pg_temp.err('C28 bundle whose contents are all owned cannot be added', format('SELECT add_to_cart(%s,%s)', :u2, :b1), 'GV004');

SELECT generate_keys(:pub1, :g2, 1) AS key1 \gset
SELECT generate_keys(:pub1, :g2, 1) AS key2 \gset
SELECT pg_temp.chk('K01 key format XXXXX-XXXXX-XXXXX', :'key1' ~ '^[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}$');
SELECT pg_temp.ok('K02 key is redeemed', format('SELECT redeem_key(%s, %L)', :u1, :'key1'));
SELECT pg_temp.err('K03 used key → GV007', format('SELECT redeem_key(%s, %L)', :u4, :'key1'), 'GV007');
SELECT pg_temp.err('K04 nonexistent key → GV007', format('SELECT redeem_key(%s, ''AAAAA-BBBBB-CCCCC'')', :u4), 'GV007');
SELECT pg_temp.err('K05 age rating on key → GV005', format('SELECT redeem_key(%s, %L)', :u3, :'key2'), 'GV005');
SELECT pg_temp.err('K06 keys cannot be generated for a bundle', format('SELECT generate_keys(%s,%s,1)', :pub1, :b1), 'GV019');
SELECT pg_temp.err('K07 second license with the same key (UNIQUE key_code)',
    format('INSERT INTO license (user_id, product_id, key_code) VALUES (%s, %s, %L)', :u4, :g2, :'key1'), '23505');

SELECT pg_temp.err('G01 review without license → GV012', format('SELECT write_review(%s,%s,true,''x'')', :u4, :g1), 'GV012');
SELECT pg_temp.ok('G02 session starts', format('SELECT start_session(%s,%s)', :u1, :g1));
SELECT pg_temp.err('G03 second open session → GV017', format('SELECT start_session(%s,%s)', :u1, :g1), 'GV017');
SELECT pg_temp.ok('G04 session ends', format('SELECT end_session(%s,%s)', :u1, :g1));
SELECT pg_temp.err('G05 ending with no open session → GV017', format('SELECT end_session(%s,%s)', :u1, :g1), 'GV017');
SELECT pg_temp.err('G06 session for a DLC → GV012 (trigger)', format('SELECT start_session(%s,%s)', :u1, :d1), 'GV012');
SELECT pg_temp.ok('G07 review is written', format('SELECT write_review(%s,%s,true,''great game'')', :u1, :g1));
SELECT pg_temp.err('G08 second review → GV021', format('SELECT write_review(%s,%s,false,''x'')', :u1, :g1), 'GV021');
SELECT pg_temp.err('G09 DLC cannot be reviewed → GV012', format('SELECT write_review(%s,%s,true,''x'')', :u1, :d1), 'GV012');
SELECT pg_temp.chk('G10 review_score = 100, 1 review',
    (SELECT review_score = 100 AND review_count = 1 FROM v_game_review_score WHERE product_id = :g1));
SELECT pg_temp.ok('G11 achievement unlocked', format('SELECT unlock_achievement(%s,%s,%s::smallint)', :u1, :g1, :a1));
SELECT pg_temp.err('G12 achievement without license → GV012', format('SELECT unlock_achievement(%s,%s,%s::smallint)', :u4, :g1, :a1), 'GV012');
SELECT pg_temp.err('G13 achievement with another game''s license (direct INSERT) → GV012',
    format('INSERT INTO unlock (license_id, product_id, ach_no) VALUES (active_license(%s,%s), %s, %s)', :u2, :g3, :g1, :a1), 'GV012');
SELECT pg_temp.err('G14 overlapping play session (exclusion)',
    format('INSERT INTO play_session VALUES (active_license(%s,%s), now() - interval ''2 hours'', now() - interval ''1 hour'');
            INSERT INTO play_session VALUES (active_license(%s,%s), now() - interval ''90 minutes'', now() - interval ''30 minutes'')',
           :u2, :g1, :u2, :g1), '23P01');
SELECT pg_temp.chk('G15 v_library u1: g1, d1, g2 (key)', (SELECT count(*) = 3 FROM v_library WHERE user_id = :u1));
SELECT pg_temp.chk('G16 v_achievement_rarity works', (SELECT unlocked_by = 1 FROM v_achievement_rarity WHERE product_id = :g1 AND ach_no = :a1));

SELECT grant_item(:u1, :g1, :def1::smallint) AS item1 \gset
SELECT grant_item(:u1, :g1, :def2::smallint) AS item2 \gset
SELECT pg_temp.err('M01 item drop without license → GV012', format('SELECT grant_item(%s,%s,%s::smallint)', :u4, :g1, :def1), 'GV012');
SELECT pg_temp.err('M02 non-marketable item → GV011', format('SELECT list_item(%s,%s,5)', :u1, :item2), 'GV011');
SELECT pg_temp.err('M03 someone else''s item → GV011', format('SELECT list_item(%s,%s,5)', :u2, :item1), 'GV011');
SELECT pg_temp.err('M04 below the minimum price → GV011', format('SELECT list_item(%s,%s,0.01)', :u1, :item1), 'GV011');
SELECT list_item(:u1, :item1, 10) AS listing1 \gset
SELECT pg_temp.err('M05 second active listing for the same item → GV011', format('SELECT list_item(%s,%s,12)', :u1, :item1), 'GV011');
SELECT pg_temp.err('M06 second active listing (direct INSERT, partial unique)',
    format('INSERT INTO listing (item_id, seller_id, ask_price) VALUES (%s,%s,12)', :item1, :u1), '23505');
SELECT pg_temp.err('M07 cannot buy own listing → GV011', format('SELECT buy_listing_lock(%s,%s)', :listing1, :u1), 'GV011');
SELECT pg_temp.err('M08 SSI method outside SERIALIZABLE → GV020', format('SELECT buy_listing_ssi(%s,%s)', :listing1, :u2), 'GV020');
SELECT wallet_id AS plat FROM wallet WHERE owner_kind = 'platform' \gset
SELECT balance AS plat_before FROM wallet WHERE wallet_id = :plat \gset
SELECT pg_temp.ok('M09 listing is bought (Method A)', format('SELECT buy_listing_lock(%s,%s)', :listing1, :u2));
SELECT pg_temp.chk('M10 item moved to buyer, listing sold',
    (SELECT owner_id = :u2 FROM item WHERE item_id = :item1)
    AND (SELECT status = 'sold' AND buyer_id = :u2 AND sold_at IS NOT NULL FROM listing WHERE listing_id = :listing1));
SELECT pg_temp.chk('M11 money: buyer −10, seller +9, platform +1 (fee 10%)',
    pg_temp.bal(:u2) = 390 AND pg_temp.bal(:u1) = 374
    AND (SELECT balance FROM wallet WHERE wallet_id = :plat) = :plat_before + 1);
SELECT pg_temp.err('M12 sold listing cannot be sold again → GV010', format('SELECT buy_listing_lock(%s,%s)', :listing1, :u4), 'GV010');
SELECT pg_temp.chk('M13a try_buy_listing returns false on a business error', try_buy_listing(:listing1, :u4, 'lock') = false);
SELECT pg_temp.chk('M13b attempt logged to market_attempt as GV010',
    EXISTS (SELECT 1 FROM market_attempt WHERE listing_id = :listing1 AND result = 'GV010'));
SELECT pg_temp.err('M14 non-seller cannot cancel → GV014', format('SELECT cancel_listing(%s,%s)', :u4, :listing1), 'GV014');
SELECT list_item(:u2, :item1, 20) AS listing2 \gset
SELECT pg_temp.ok('M15 seller cancels own listing', format('SELECT cancel_listing(%s,%s)', :u2, :listing2));
SELECT pg_temp.err('M16 cancelled listing cannot be bought → GV010', format('SELECT buy_listing_lock(%s,%s)', :listing2, :u1), 'GV010');

SELECT pg_temp.ok('R01 refund request for the DLC line', format('SELECT request_refund(%s,%s,2::smallint)', :u1, :o1));
SELECT max(refund_id) AS r1 FROM refund_req \gset
SELECT pg_temp.err('R02 second request for the same line → GV008', format('SELECT request_refund(%s,%s,2::smallint)', :u1, :o1), 'GV008');
SELECT pg_temp.err('R03 non-admin cannot approve → GV014', format('SELECT approve_refund(%s,%s)', 999999, :r1), 'GV014');
SELECT pg_temp.chk('R04 balance before is 374 (500 − 120 − 15 gift + 9 market)', pg_temp.bal(:u1) = 374);
SELECT pg_temp.ok('R05 refund is approved', format('SELECT approve_refund(%s,%s)', :adm, :r1));
SELECT pg_temp.chk('R06 money refunded (374 + 20), license revoked, order partially_refunded',
    pg_temp.bal(:u1) = 394 AND NOT owns_product(:u1, :d1)
    AND (SELECT status FROM orders WHERE order_id = :o1) = 'partially_refunded');
SELECT pg_temp.err('R07 approved request cannot be approved again → GV008', format('SELECT approve_refund(%s,%s)', :adm, :r1), 'GV008');
INSERT INTO play_session (license_id, started_at, ended_at)
VALUES (active_license(:u1, :g1), now() - interval '5 hours', now() - interval '2 hours');
SELECT pg_temp.err('R08 game played for 3 hours cannot be refunded → GV008', format('SELECT request_refund(%s,%s,1::smallint)', :u1, :o1), 'GV008');
SELECT pg_temp.ok('R09 u4 tops up and buys g3', format('SELECT top_up(%s,300), add_to_cart(%s,%s), checkout(%s)', :u4, :u4, :g3, :u4));
SELECT max(order_id) AS o4 FROM orders WHERE user_id = :u4 \gset
UPDATE orders SET created_at = now() - interval '15 days' WHERE order_id = :o4;
SELECT pg_temp.err('R10 15-day-old order cannot be refunded → GV008', format('SELECT request_refund(%s,%s,1::smallint)', :u4, :o4), 'GV008');
SELECT pg_temp.err('R11 someone else''s order → GV008', format('SELECT request_refund(%s,%s,1::smallint)', :u2, :o1), 'GV008');
SELECT pg_temp.ok('R12 u4 buys g1', format('SELECT add_to_cart(%s,%s), checkout(%s)', :u4, :g1, :u4));
SELECT max(order_id) AS o5 FROM orders WHERE user_id = :u4 \gset
SELECT request_refund(:u4, :o5, 1::smallint) AS r2 \gset
SELECT pg_temp.ok('R13 request is rejected', format('SELECT reject_refund(%s,%s)', :adm, :r2));
SELECT pg_temp.chk('R14 license still active after rejection', owns_product(:u4, :g1));
SELECT request_refund(:u4, :o5, 1::smallint) AS r3 \gset
SELECT pg_temp.ok('R15 new request is approved', format('SELECT approve_refund(%s,%s)', :adm, :r3));
SELECT pg_temp.chk('R16 order refunded', (SELECT status FROM orders WHERE order_id = :o5) = 'refunded');
SELECT pg_temp.ok('R17 refunded game can be bought again', format('SELECT add_to_cart(%s,%s), checkout(%s)', :u4, :g1, :u4));
SELECT pg_temp.chk('R18 g1 for u4: 1 revoked + 1 active license',
    (SELECT count(*) FILTER (WHERE status = 'revoked') = 1 AND count(*) FILTER (WHERE status = 'active') = 1
       FROM license WHERE user_id = :u4 AND product_id = :g1));

SELECT pg_temp.err('F01 request to self → GV018', format('SELECT send_friend_request(%s,%s)', :u1, :u1), 'GV018');
SELECT pg_temp.ok('F02 block', format('SELECT block_user(%s,%s)', :u3, :u1));
SELECT pg_temp.err('F03 request to a blocked user → GV018', format('SELECT send_friend_request(%s,%s)', :u1, :u3), 'GV018');
SELECT pg_temp.err('F04 reply with no pending request → GV018', format('SELECT respond_friend_request(%s,%s,true)', :u4, :u1), 'GV018');

SELECT grant_item(:u4, :g1, :def1::smallint) AS item3 \gset
SELECT list_item(:u4, :item3, 5) AS listing3 \gset
SELECT pg_temp.ok('A01 ban', format('SELECT ban_user(%s,%s)', :adm, :u4));
SELECT pg_temp.chk('A02 banned user''s listing is cancelled', (SELECT status FROM listing WHERE listing_id = :listing3) = 'cancelled');
SELECT pg_temp.err('A03 banned user cannot top up → GV001', format('SELECT top_up(%s,10)', :u4), 'GV001');
SELECT pg_temp.err('A04 banned user cannot write a review → GV001', format('SELECT write_review(%s,%s,true,''x'')', :u4, :g1), 'GV001');
SELECT pg_temp.ok('A05 unban', format('SELECT unban_user(%s,%s)', :adm, :u4));
SELECT pg_temp.chk('A06 pub1 amount due > 0', (SELECT due > 0 FROM v_publisher_due WHERE publisher_id = :pub1));
SELECT pg_temp.ok('A07 publisher payout', format('SELECT pay_publisher(%s,%s)', :adm, :pub1));
SELECT pg_temp.chk('A08 amount due is 0 after payout', (SELECT due = 0 FROM v_publisher_due WHERE publisher_id = :pub1));
SELECT pg_temp.err('A09 nothing due → GV009', format('SELECT pay_publisher(%s,%s)', :adm, :pub1), 'GV009');
SELECT pg_temp.ok('A10 reports are refreshed', 'SELECT refresh_reports()');
SELECT pg_temp.chk('A11 ROLLUP report has a grand total row',
    EXISTS (SELECT 1 FROM mv_sales_by_month WHERE month IS NULL AND publisher IS NULL AND product_type IS NULL));
SELECT pg_temp.chk('A12 v_recommendations can be queried', (SELECT count(*) >= 0 FROM v_recommendations WHERE user_id = :u2));

SELECT pg_temp.ok('L01 sign-up with password', 'SELECT sign_up(''ut_dana'', ''dana@ut.test'', DATE ''2000-01-01'', ''TR'', ''secret1'')');
SELECT user_id AS u5 FROM app_user WHERE username = 'ut_dana' \gset
SELECT pg_temp.chk('L02 password is a bcrypt hash, not plain text', (SELECT password_hash LIKE '$2a$%' AND password_hash <> 'secret1' FROM app_user WHERE user_id = :u5));
SELECT pg_temp.err('L03 short password is rejected', 'SELECT sign_up(''ut_eda'', ''eda@ut.test'', DATE ''2000-01-01'', ''TR'', ''abc'')', 'GV019');
SELECT pg_temp.chk('L04 login with the right password (case-insensitive username)', login_user('UT_Dana', 'secret1') = :u5);
SELECT pg_temp.err('L05 wrong password', 'SELECT login_user(''ut_dana'', ''wrong!!'')', 'GV022');
SELECT pg_temp.err('L06 nonexistent user gets the same error', 'SELECT login_user(''nobody_here'', ''secret1'')', 'GV022');
SELECT pg_temp.err('L07 account without a password cannot log in', 'SELECT login_user(''ut_bob'', '''')', 'GV022');
SELECT pg_temp.err('L08 cannot change with a wrong old password', format('SELECT change_password(%s, ''nope123'', ''newpass1'')', :u5), 'GV022');
SELECT pg_temp.ok('L09 password is changed', format('SELECT change_password(%s, ''secret1'', ''newpass1'')', :u5));
SELECT pg_temp.chk('L10 new password works', login_user('ut_dana', 'newpass1') = :u5);
SELECT pg_temp.err('L11 old password no longer works', 'SELECT login_user(''ut_dana'', ''secret1'')', 'GV022');
SELECT pg_temp.ok('L12 user is banned', format('SELECT ban_user(%s,%s)', :adm, :u5));
SELECT pg_temp.err('L13 banned user cannot log in even with the right password', 'SELECT login_user(''ut_dana'', ''newpass1'')', 'GV001');

SELECT pg_temp.ok('Z01 all deferred rules pass at commit', 'SET CONSTRAINTS ALL IMMEDIATE');
SELECT pg_temp.chk('Z02 v_ledger_check is empty', NOT EXISTS (SELECT 1 FROM v_ledger_check));
SELECT pg_temp.chk('Z03 v_transfer_check is empty', NOT EXISTS (SELECT 1 FROM v_transfer_check));

\o
\set QUIET off
SELECT n, CASE WHEN pass THEN 'PASS' ELSE 'FAIL' END AS result, label, left(detail, 90) AS detail
  FROM t_result ORDER BY n;
SELECT count(*) FILTER (WHERE pass) AS passed, count(*) FILTER (WHERE NOT pass) AS failed, count(*) AS total
  FROM t_result;
ROLLBACK;
