\set ON_ERROR_STOP on
\set QUIET on
SET search_path = gamevault;
CREATE SCHEMA IF NOT EXISTS gv_test;
DROP TABLE IF EXISTS gv_test.t2_ctx;
CREATE TABLE gv_test.t2_ctx (method text PRIMARY KEY, listing_id bigint, first_buyer bigint, started_at timestamptz);

DO $$
DECLARE
    v_game bigint; v_def smallint; v_seller bigint; v_first bigint; v_u bigint;
    v_tag text := to_char(clock_timestamp(), 'HH24MISSUS');
    m text; i int;
BEGIN
    SELECT d.product_id, d.def_no INTO v_game, v_def
      FROM item_def d JOIN product p USING (product_id)
     WHERE d.marketable ORDER BY current_price(d.product_id), d.product_id, d.def_no LIMIT 1;

    v_seller := register_user('t2_seller_' || v_tag, 't2s' || v_tag || '@t.test', DATE '1990-01-01', 'TR');
    PERFORM top_up(v_seller, 500);
    PERFORM add_to_cart(v_seller, v_game);
    PERFORM checkout(v_seller);

    FOREACH m IN ARRAY ARRAY['lock', 'ssi'] LOOP
        v_first := NULL;
        FOR i IN 0 .. 49 LOOP
            v_u := register_user(format('t2_%s_%s_%s', m, i, v_tag), format('t2%s%s%s@t.test', m, i, v_tag),
                                 DATE '1990-01-01', 'TR');
            PERFORM top_up(v_u, 100);
            v_first := coalesce(v_first, v_u);
        END LOOP;
        INSERT INTO gv_test.t2_ctx VALUES
            (m, list_item(v_seller, grant_item(v_seller, v_game, v_def), 25), v_first, clock_timestamp());
    END LOOP;
END $$;

\set QUIET off
SELECT * FROM gv_test.t2_ctx;
