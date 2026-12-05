\set ON_ERROR_STOP on
\set QUIET on
SET search_path = gamevault;
CREATE SCHEMA IF NOT EXISTS gv_test;
DROP TABLE IF EXISTS gv_test.ctx;
CREATE TABLE gv_test.ctx (name text PRIMARY KEY, val bigint);

DO $$
DECLARE
    v_game bigint; v_def smallint; v_seller bigint; v_a bigint; v_b bigint; v_c bigint;
    v_tag text := to_char(clock_timestamp(), 'HH24MISSUS');
    i1 bigint; i2 bigint; i3 bigint;
BEGIN
    SELECT d.product_id, d.def_no INTO v_game, v_def
      FROM item_def d JOIN product p USING (product_id)
     WHERE d.marketable ORDER BY current_price(d.product_id), d.product_id, d.def_no LIMIT 1;

    v_seller := register_user('t_seller_' || v_tag, 'seller' || v_tag || '@t.test', DATE '1990-01-01', 'TR');
    v_a := register_user('t_buyerA_' || v_tag, 'a' || v_tag || '@t.test', DATE '1990-01-01', 'TR');
    v_b := register_user('t_buyerB_' || v_tag, 'b' || v_tag || '@t.test', DATE '1990-01-01', 'TR');
    v_c := register_user('t_buyerC_' || v_tag, 'c' || v_tag || '@t.test', DATE '1990-01-01', 'TR');

    PERFORM top_up(v_seller, 500);
    PERFORM add_to_cart(v_seller, v_game);
    PERFORM checkout(v_seller);
    i1 := grant_item(v_seller, v_game, v_def);
    i2 := grant_item(v_seller, v_game, v_def);
    i3 := grant_item(v_seller, v_game, v_def);

    PERFORM top_up(v_a, 100);
    PERFORM top_up(v_b, 100);
    PERFORM top_up(v_c, 50);

    INSERT INTO gv_test.ctx VALUES
        ('t1_listing', list_item(v_seller, i1, 40)),
        ('t1_buyer_a', v_a), ('t1_buyer_b', v_b),
        ('t3_listing_1', list_item(v_seller, i2, 40)),
        ('t3_listing_2', list_item(v_seller, i3, 40)),
        ('t3_buyer', v_c);
END $$;

\set QUIET off
SELECT * FROM gv_test.ctx ORDER BY name;
