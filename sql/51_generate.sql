SET search_path = gamevault;
SELECT setseed(0.42);

CREATE FUNCTION pg_temp.pick(a bigint[]) RETURNS bigint
LANGUAGE sql VOLATILE AS $$ SELECT a[1 + floor(random() * cardinality(a))::int] $$;

CREATE FUNCTION pg_temp.seed_users(p_count int) RETURNS int
LANGUAGE plpgsql AS $$
DECLARE
    i int; v_birth date; v_name text;
    v_first text[] := ARRAY['cozy','pixel','star','moon','lucky','sleepy','brave','tiny','wild','happy',
                            'dark','frosty','sunny','silent','crazy','golden','shadow','cloud','berry','rusty'];
    v_second text[] := ARRAY['farmer','gamer','wolf','fox','panda','knight','witch','miner','fisher','racer',
                             'ninja','pilot','baker','dragon','ghost','cat','bunny','hunter','wizard','sailor'];
    v_countries text[] := ARRAY['TR','TR','TR','TR','US','US','DE','FR','GB','JP','BR','PL','NL','KR'];
BEGIN
    PERFORM sign_up('idil', 'idil@mail.test', DATE '2003-05-05', 'TR', 'idil123');
    FOR i IN 1 .. p_count - 1 LOOP
        IF random() < 0.08 THEN
            v_birth := current_date - (10 * 365 + floor(random() * 7 * 365))::int;
        ELSE
            v_birth := current_date - (18 * 365 + 5 + floor(random() * 37 * 365))::int;
        END IF;
        v_name := v_first[1 + floor(random() * 20)::int] || v_second[1 + floor(random() * 20)::int] || i;
        PERFORM register_user(v_name, v_name || '@mail.test', v_birth,
                              v_countries[1 + floor(random() * 14)::int]::char(2));
    END LOOP;
    UPDATE app_user SET joined_at = now() - (random() * 900) * interval '1 day' WHERE username <> 'idil';
    UPDATE app_user SET joined_at = now() - interval '800 days' WHERE username = 'idil';
    UPDATE app_user SET password_hash = (SELECT public.crypt('gamevault', public.gen_salt('bf'))) WHERE username <> 'idil';
    RETURN p_count;
END $$;

CREATE FUNCTION pg_temp.seed_idil() RETURNS void
LANGUAGE plpgsql AS $$
DECLARE v_idil bigint := (SELECT user_id FROM app_user WHERE username = 'idil');
BEGIN
    PERFORM top_up(v_idil, 1000);
    PERFORM add_to_cart(v_idil, (SELECT product_id FROM product WHERE title = 'Stardew Valley'));
    PERFORM checkout(v_idil);
    PERFORM top_up(v_idil, 500);
    PERFORM add_to_cart(v_idil, (SELECT product_id FROM product WHERE title = 'Disney Dreamlight Valley'));
    PERFORM add_to_cart(v_idil, (SELECT product_id FROM product WHERE title = 'Disney Dreamlight Valley: A Rift in Time'));
    PERFORM checkout(v_idil);
    PERFORM add_to_wishlist(v_idil, (SELECT product_id FROM product WHERE title = 'Coral Island'));
    PERFORM add_to_wishlist(v_idil, (SELECT product_id FROM product WHERE title = 'Sun Haven'));
END $$;

CREATE FUNCTION pg_temp.seed_catalog_extras() RETURNS void
LANGUAGE plpgsql AS $$
DECLARE r record;
BEGIN
    FOR r IN SELECT product_id, publisher_id FROM product ORDER BY random() LIMIT 30 LOOP
        IF random() < 0.4 THEN
            PERFORM create_discount(r.publisher_id, r.product_id, (ARRAY[10, 20, 25, 33, 50, 75])[1 + floor(random() * 6)::int],
                                    now() - interval '2 days', now() + interval '12 days');
        ELSE
            PERFORM create_discount(r.publisher_id, r.product_id, (ARRAY[10, 20, 25, 50])[1 + floor(random() * 4)::int],
                                    now() - interval '200 days' + random() * interval '100 days',
                                    now() - interval '90 days');
        END IF;
    END LOOP;
    PERFORM generate_keys(publisher_id, product_id, 5)
       FROM product WHERE product_type = 'game' ORDER BY product_id LIMIT 30;
END $$;

CREATE FUNCTION pg_temp.seed_products(p_target int) RETURNS int
LANGUAGE plpgsql AS $$
DECLARE
    r record; v_id bigint; v_pub bigint; v_dev bigint; v_dlcs int;
    v_adj text[] := ARRAY['Crystal','Hollow','Silent','Ember','Frost','Golden','Iron','Lunar','Mossy','Neon',
                          'Painted','Quiet','Rusty','Scarlet','Sunken','Tidal','Velvet','Wandering','Whispering',
                          'Amber','Broken','Cloudy','Distant','Hidden'];
    v_noun text[] := ARRAY['Harbor','Orchard','Kingdom','Frontier','Lighthouse','Caverns','Archipelago','Garden',
                           'Outpost','Citadel','Meadow','Station','Forge','Lagoon','Tavern','Express','Odyssey',
                           'Wilds','Bakery','Islands'];
    v_pubs bigint[] := ARRAY(SELECT company_id FROM publisher ORDER BY company_id);
    v_devs bigint[] := ARRAY(SELECT company_id FROM developer ORDER BY company_id);
    v_tags bigint[] := ARRAY(SELECT tag_id FROM tag ORDER BY tag_id);
    v_games int := (p_target - (SELECT count(*) FROM product)) * 82 / 100;
BEGIN
    FOR r IN SELECT a || ' ' || b AS title
               FROM unnest(v_adj) WITH ORDINALITY x(a, i), unnest(v_noun) WITH ORDINALITY y(b, j)
              WHERE a || ' ' || b NOT IN (SELECT title FROM product)
              ORDER BY i, j LOOP
        EXIT WHEN v_games = 0;
        CONTINUE WHEN random() < 0.5;
        v_pub := pg_temp.pick(v_pubs);
        v_dev := CASE WHEN v_pub = ANY (v_devs) AND random() < 0.6 THEN v_pub ELSE pg_temp.pick(v_devs) END;
        v_id := publish_product(v_pub, r.title, 'game',
                                (ARRAY[49, 79, 99, 129, 149, 199, 249, 299, 399])[1 + floor(random() * 9)::int],
                                DATE '2015-01-01' + floor(random() * (current_date - DATE '2015-01-01'))::int,
                                (ARRAY[0, 3, 7, 7, 12, 12, 16, 18])[1 + floor(random() * 8)::int]::smallint);
        PERFORM set_developers(v_pub, v_id, ARRAY[v_dev]);
        PERFORM set_tags(v_pub, v_id, ARRAY(SELECT DISTINCT pg_temp.pick(v_tags) FROM generate_series(1, 2 + floor(random() * 3)::int)));
        PERFORM set_platforms(v_pub, v_id, ARRAY['windows'] || CASE WHEN random() < 0.4 THEN ARRAY['macos'] ELSE '{}' END
                                                       || CASE WHEN random() < 0.25 THEN ARRAY['linux'] ELSE '{}' END);
        PERFORM add_achievement(v_pub, v_id, x)
           FROM unnest(ARRAY['First Steps','Getting Started','Halfway There','Veteran','Completionist']) x;
        PERFORM add_item_def(v_pub, v_id, split_part(r.title, ' ', 2) || ' Charm',
                             (ARRAY['common','common','uncommon','rare','legendary'])[1 + floor(random() * 5)::int], true);
        v_games := v_games - 1;
    END LOOP;

    v_dlcs := p_target - (SELECT count(*) FROM product);
    FOR r IN SELECT p.product_id, p.title, p.publisher_id, p.age_rating, p.base_price, p.release_date
               FROM product p
              WHERE p.product_type = 'game' AND p.product_id NOT IN (SELECT product_id FROM pg_temp.seed_catalog)
              ORDER BY random() LIMIT v_dlcs LOOP
        PERFORM publish_product(r.publisher_id,
                                r.title || ': ' || (ARRAY['Expansion Pass','Deluxe Pack','Soundtrack','Season Pass'])[1 + floor(random() * 4)::int],
                                'dlc', round(r.base_price * (0.2 + random() * 0.3)::numeric) - 0.01,
                                least(current_date, r.release_date + floor(random() * 700)::int),
                                r.age_rating, r.product_id);
    END LOOP;
    RETURN (SELECT count(*) FROM product);
END $$;

CREATE FUNCTION pg_temp.seed_friends(p_count int) RETURNS int
LANGUAGE plpgsql AS $$
DECLARE i int; v_u bigint; v_v bigint; v_users bigint[] := ARRAY(SELECT user_id FROM app_user ORDER BY user_id);
BEGIN
    FOR i IN 1 .. p_count LOOP
        v_u := pg_temp.pick(v_users);
        v_v := pg_temp.pick(v_users);
        BEGIN
            PERFORM send_friend_request(v_u, v_v);
            IF random() < 0.8 THEN
                PERFORM respond_friend_request(v_v, v_u, true);
            END IF;
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
    END LOOP;
    RETURN p_count;
END $$;

CREATE FUNCTION pg_temp.seed_orders(p_count int) RETURNS int
LANGUAGE plpgsql AS $$
DECLARE
    i int; k int; v_ok int := 0;
    v_u bigint; v_p bigint; v_base bigint; v_gift bigint;
    v_users bigint[] := ARRAY(SELECT user_id FROM app_user WHERE username <> 'idil' ORDER BY user_id);
    v_games bigint[] := ARRAY(SELECT product_id FROM product WHERE product_type = 'game' ORDER BY product_id);
    v_cat_games bigint[] := ARRAY(SELECT product_id FROM product WHERE product_type = 'game'
                                    AND product_id IN (SELECT product_id FROM pg_temp.seed_catalog) ORDER BY product_id);
    v_all bigint[] := ARRAY(SELECT product_id FROM product ORDER BY product_id);
BEGIN
    FOR i IN 1 .. p_count LOOP
        v_u := pg_temp.pick(v_users);
        BEGIN
            IF (SELECT balance FROM wallet WHERE user_id = v_u) < 1000 THEN
                PERFORM top_up(v_u, 1000);
            END IF;
            FOR k IN 1 .. 1 + (random() < 0.3)::int LOOP
                IF random() < 0.55 THEN
                    v_p := pg_temp.pick(v_cat_games);
                ELSIF random() < 0.45 THEN
                    v_p := pg_temp.pick(v_games);
                ELSE
                    v_p := pg_temp.pick(v_all);
                END IF;
                SELECT base_game_id INTO v_base FROM dlc WHERE product_id = v_p;
                IF FOUND AND NOT owns_product(v_u, v_base) THEN
                    PERFORM add_to_cart(v_u, v_base);
                END IF;
                IF NOT owns_product(v_u, v_p) THEN
                    PERFORM add_to_cart(v_u, v_p);
                END IF;
            END LOOP;
            v_gift := NULL;
            IF random() < 0.03 THEN
                SELECT friend_id INTO v_gift FROM v_friends WHERE user_id = v_u ORDER BY random() LIMIT 1;
            END IF;
            PERFORM checkout(v_u, v_gift);
            v_ok := v_ok + 1;
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
        DELETE FROM cart_item WHERE user_id = v_u;
    END LOOP;
    RETURN v_ok;
END $$;

CREATE FUNCTION pg_temp.seed_community() RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    r record; i int; v_u bigint;
    v_users bigint[] := ARRAY(SELECT user_id FROM app_user ORDER BY user_id);
    v_all bigint[] := ARRAY(SELECT product_id FROM product ORDER BY product_id);
BEGIN
    FOR r IN SELECT key_code FROM product_key ORDER BY key_code LIMIT 75 LOOP
        BEGIN
            PERFORM redeem_key(pg_temp.pick(v_users), r.key_code);
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
    END LOOP;

    FOR i IN 1 .. 8000 LOOP
        PERFORM add_to_wishlist(pg_temp.pick(v_users), pg_temp.pick(v_all));
    END LOOP;

    FOR r IN SELECT l.user_id, l.product_id
               FROM license l JOIN product p USING (product_id)
              WHERE l.status = 'active' AND p.product_type = 'game' AND random() < 0.12
                AND l.user_id <> (SELECT user_id FROM app_user WHERE username = 'idil')
                AND NOT EXISTS (SELECT 1 FROM review rv WHERE rv.license_id = l.license_id) LOOP
        PERFORM write_review(r.user_id, r.product_id, random() < 0.8,
                             (ARRAY['Great game!','Not bad.','Too short.','Loved the story.','Buggy but fun.',
                                    'Masterpiece.','Would not recommend.','So relaxing.','Played it with friends, great time.',
                                    'Amazing game.','Worth the price.'])[1 + floor(random() * 11)::int]);
    END LOOP;

    FOR r IN SELECT l.user_id, d.product_id, d.def_no
               FROM license l
               JOIN LATERAL (SELECT product_id, def_no FROM item_def x
                              WHERE x.product_id = l.product_id ORDER BY random() LIMIT 1) d ON true
              WHERE l.status = 'active'
              ORDER BY random() LIMIT 5000 LOOP
        PERFORM grant_item(r.user_id, r.product_id, r.def_no);
    END LOOP;

    FOR r IN SELECT i.item_id, i.owner_id, d.rarity
               FROM item i JOIN item_def d USING (product_id, def_no)
              WHERE d.marketable AND random() < 0.6 LOOP
        PERFORM list_item(r.owner_id, r.item_id,
                          round((CASE r.rarity WHEN 'common' THEN 5 WHEN 'uncommon' THEN 20
                                               WHEN 'rare' THEN 80 ELSE 400 END * (0.5 + random()))::numeric, 2));
    END LOOP;

    FOR r IN SELECT listing_id, seller_id FROM listing WHERE status = 'active' AND random() < 0.5 LOOP
        LOOP
            v_u := pg_temp.pick(v_users);
            EXIT WHEN v_u <> r.seller_id;
        END LOOP;
        BEGIN
            PERFORM buy_listing_lock(r.listing_id, v_u);
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
    END LOOP;
END $$;

CREATE FUNCTION pg_temp.seed_history() RETURNS void
LANGUAGE plpgsql AS $$
DECLARE v_idil bigint := (SELECT user_id FROM app_user WHERE username = 'idil');
BEGIN
    UPDATE orders SET created_at = now() - interval '15 days' - random() * interval '350 days'
     WHERE order_id <= (SELECT max(order_id) - 1000 FROM orders) AND user_id <> v_idil;
    UPDATE orders SET created_at = now() - interval '400 days' WHERE user_id = v_idil;
    UPDATE license l SET acquired_at = o.created_at FROM orders o WHERE o.order_id = l.order_id;

    INSERT INTO play_session (license_id, started_at, ended_at)
    SELECT l.license_id,
           l.acquired_at + s.n * interval '1 day' + random() * interval '10 hours',
           l.acquired_at + s.n * interval '1 day' + interval '10 hours' + (10 + random() * 300) * interval '1 minute'
      FROM license l
      JOIN product p ON p.product_id = l.product_id AND p.product_type = 'game'
     CROSS JOIN LATERAL generate_series(1, 1 + (l.license_id % 3)::int) AS s(n)
     WHERE l.status = 'active' AND l.acquired_at < now() - interval '15 days'
       AND l.user_id <> v_idil
       AND (l.license_id * 7919) % 100 < 35;

    INSERT INTO play_session (license_id, started_at, ended_at)
    SELECT l.license_id,
           l.acquired_at + s.n * interval '1 day' + interval '19 hours',
           l.acquired_at + s.n * interval '1 day' + interval '19 hours' + (60 + random() * 180) * interval '1 minute'
      FROM license l
      JOIN product p ON p.product_id = l.product_id AND p.product_type = 'game'
     CROSS JOIN generate_series(1, 120) AS s(n)
     WHERE l.user_id = v_idil AND random() < 0.6;

    INSERT INTO unlock (license_id, product_id, ach_no, unlocked_at)
    SELECT l.license_id, a.product_id, a.ach_no, l.acquired_at + interval '1 day'
      FROM license l
      JOIN achievement a ON a.product_id = l.product_id
     WHERE l.status = 'active'
       AND EXISTS (SELECT 1 FROM play_session s WHERE s.license_id = l.license_id)
       AND (l.user_id = v_idil OR random() < 0.25);

    PERFORM write_review(v_idil, (SELECT product_id FROM product WHERE title = 'Stardew Valley'), true,
                         'My favourite game, I have played it for hundreds of hours.');
    PERFORM write_review(v_idil, (SELECT product_id FROM product WHERE title = 'Disney Dreamlight Valley'), true,
                         'So cute, I play a little every day.');
END $$;

CREATE FUNCTION pg_temp.seed_refunds() RETURNS void
LANGUAGE plpgsql AS $$
DECLARE r record; v_id bigint; v_roll float8; v_admins bigint[] := ARRAY(SELECT admin_id FROM admin);
BEGIN
    FOR r IN SELECT o.user_id, ol.order_id, ol.line_no
               FROM order_line ol JOIN orders o USING (order_id)
              WHERE o.created_at > now() - interval '14 days' AND ol.gift_to IS NULL
              ORDER BY ol.order_id DESC LIMIT 300 LOOP
        BEGIN
            v_id := request_refund(r.user_id, r.order_id, r.line_no);
            v_roll := random();
            IF v_roll < 0.60 THEN
                PERFORM approve_refund(pg_temp.pick(v_admins), v_id);
            ELSIF v_roll < 0.90 THEN
                PERFORM reject_refund(pg_temp.pick(v_admins), v_id);
            END IF;
        EXCEPTION WHEN OTHERS THEN NULL;
        END;
    END LOOP;

    PERFORM pay_publisher(1, publisher_id) FROM v_publisher_due WHERE due > 0;
    PERFORM ban_user(1, user_id) FROM (SELECT user_id FROM app_user ORDER BY user_id DESC LIMIT 50) u;
END $$;

CREATE TEMP TABLE seed_catalog AS SELECT product_id FROM product;
\echo '   products'
SELECT pg_temp.seed_products(300);
\echo '   users'
SELECT pg_temp.seed_users(5000);
SELECT pg_temp.seed_idil();
SELECT pg_temp.seed_catalog_extras();
\echo '   friendships'
SELECT 'SELECT pg_temp.seed_friends(2000)' FROM generate_series(1, 6) \gexec
\echo '   orders (each batch is its own transaction)'
-- Procedures are not allowed, so \gexec runs each batch of 2 000 orders in its own transaction
SELECT 'SELECT pg_temp.seed_orders(2000)' FROM generate_series(1, 26) \gexec
\echo '   community, sessions, refunds'
SELECT pg_temp.seed_community();
SELECT pg_temp.seed_history();
SELECT pg_temp.seed_refunds();
SELECT refresh_reports();
ANALYZE;

SELECT 'app_user' AS table_name, count(*) AS row_count FROM app_user UNION ALL
SELECT 'product', count(*) FROM product UNION ALL
SELECT 'orders', count(*) FROM orders UNION ALL
SELECT 'order_line', count(*) FROM order_line UNION ALL
SELECT 'license', count(*) FROM license UNION ALL
SELECT 'friend_of', count(*) FROM friend_of UNION ALL
SELECT 'play_session', count(*) FROM play_session UNION ALL
SELECT 'review', count(*) FROM review UNION ALL
SELECT 'unlock', count(*) FROM unlock UNION ALL
SELECT 'item', count(*) FROM item UNION ALL
SELECT 'listing', count(*) FROM listing UNION ALL
SELECT 'refund_req', count(*) FROM refund_req UNION ALL
SELECT 'wallet_tx', count(*) FROM wallet_tx;
