SET search_path = gamevault;

CREATE TEMP TABLE csv_tag (name text);
CREATE TEMP TABLE csv_admin (name text, email text, admin_level smallint);
CREATE TEMP TABLE csv_company (n serial, name text, country char(2), is_developer boolean,
                               studio_size int, is_publisher boolean, market_fee_pct numeric);
CREATE TEMP TABLE csv_game (n serial, title text, publisher text, developers text, release_date date,
                            base_price numeric, age_rating smallint, platforms text, tags text);
CREATE TEMP TABLE csv_dlc (n serial, title text, base_game text, base_price numeric, release_date date);
CREATE TEMP TABLE csv_bundle (n serial, title text, publisher text, base_price numeric, items text);
CREATE TEMP TABLE csv_achievement (n serial, game text, name text);
CREATE TEMP TABLE csv_item (n serial, game text, name text, rarity text, marketable boolean);

\copy csv_tag FROM 'data/catalog/tags.csv' WITH (FORMAT csv, HEADER true)
\copy csv_admin FROM 'data/catalog/admins.csv' WITH (FORMAT csv, HEADER true)
\copy csv_company (name, country, is_developer, studio_size, is_publisher, market_fee_pct) FROM 'data/catalog/companies.csv' WITH (FORMAT csv, HEADER true)
\copy csv_game (title, publisher, developers, release_date, base_price, age_rating, platforms, tags) FROM 'data/catalog/games.csv' WITH (FORMAT csv, HEADER true)
\copy csv_dlc (title, base_game, base_price, release_date) FROM 'data/catalog/dlcs.csv' WITH (FORMAT csv, HEADER true)
\copy csv_bundle (title, publisher, base_price, items) FROM 'data/catalog/bundles.csv' WITH (FORMAT csv, HEADER true)
\copy csv_achievement (game, name) FROM 'data/catalog/achievements.csv' WITH (FORMAT csv, HEADER true)
\copy csv_item (game, name, rarity, marketable) FROM 'data/catalog/items.csv' WITH (FORMAT csv, HEADER true)

INSERT INTO tag (name) SELECT name FROM csv_tag;

SELECT count(create_admin(name, email, admin_level)) AS admins FROM csv_admin;

SELECT count(create_company(name, country, is_developer, studio_size, is_publisher, market_fee_pct)) AS companies
  FROM (SELECT * FROM csv_company ORDER BY n) c;

CREATE FUNCTION pg_temp.company_id(p_name text) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
    SELECT company_id INTO v FROM gamevault.company WHERE name = p_name;
    IF v IS NULL THEN
        RAISE EXCEPTION 'CSV: unknown company "%"', p_name;
    END IF;
    RETURN v;
END $$;

CREATE FUNCTION pg_temp.product_id(p_title text) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
    SELECT product_id INTO v FROM gamevault.product WHERE title = p_title;
    IF v IS NULL THEN
        RAISE EXCEPTION 'CSV: unknown product "%"', p_title;
    END IF;
    RETURN v;
END $$;

DO $$
DECLARE r record; v_pub bigint; v_id bigint; v_names text[];
BEGIN
    SELECT game INTO r FROM (SELECT game FROM csv_achievement UNION SELECT game FROM csv_item) g
     WHERE game NOT IN (SELECT title FROM csv_game) LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'CSV: unknown game "%" in achievements/items', r.game;
    END IF;

    FOR r IN SELECT * FROM csv_game ORDER BY n LOOP
        v_pub := pg_temp.company_id(r.publisher);
        v_id := publish_product(v_pub, r.title, 'game', r.base_price, r.release_date, r.age_rating);

        v_names := string_to_array(r.developers, ';');
        PERFORM set_developers(v_pub, v_id, ARRAY(SELECT pg_temp.company_id(x) FROM unnest(v_names) x));

        v_names := string_to_array(r.tags, ';');
        IF (SELECT count(*) FROM tag WHERE name = ANY (v_names)) <> cardinality(v_names) THEN
            RAISE EXCEPTION 'CSV: unknown tag in "%" (%)', r.title, r.tags;
        END IF;
        PERFORM set_tags(v_pub, v_id, ARRAY(SELECT tag_id FROM tag WHERE name = ANY (v_names)));

        PERFORM set_platforms(v_pub, v_id, string_to_array(r.platforms, ';'));
    END LOOP;

    FOR r IN SELECT d.*, p.publisher_id, p.age_rating
               FROM csv_dlc d JOIN product p ON p.title = d.base_game
              ORDER BY d.n LOOP
        PERFORM publish_product(r.publisher_id, r.title, 'dlc', r.base_price, r.release_date,
                                r.age_rating, pg_temp.product_id(r.base_game));
    END LOOP;
    IF (SELECT count(*) FROM dlc) <> (SELECT count(*) FROM csv_dlc) THEN
        RAISE EXCEPTION 'CSV: a DLC has an unknown base game';
    END IF;

    FOR r IN SELECT * FROM csv_bundle ORDER BY n LOOP
        PERFORM publish_product(pg_temp.company_id(r.publisher), r.title, 'bundle', r.base_price, current_date,
                                (SELECT max(age_rating) FROM product WHERE title = ANY (string_to_array(r.items, ';'))),
                                NULL,
                                ARRAY(SELECT pg_temp.product_id(x) FROM unnest(string_to_array(r.items, ';')) x));
    END LOOP;

    FOR r IN SELECT a.name, p.product_id, p.publisher_id
               FROM csv_achievement a JOIN product p ON p.title = a.game
              ORDER BY a.n LOOP
        PERFORM add_achievement(r.publisher_id, r.product_id, r.name);
    END LOOP;

    FOR r IN SELECT p.product_id, p.publisher_id
               FROM product p
              WHERE p.product_type = 'game'
                AND NOT EXISTS (SELECT 1 FROM achievement a WHERE a.product_id = p.product_id)
              ORDER BY p.product_id LOOP
        PERFORM add_achievement(r.publisher_id, r.product_id, x)
           FROM unnest(ARRAY['First Steps','Getting Started','Halfway There','Veteran','Completionist']) x;
    END LOOP;

    FOR r IN SELECT i.name, i.rarity, i.marketable, p.product_id, p.publisher_id
               FROM csv_item i JOIN product p ON p.title = i.game
              ORDER BY i.n LOOP
        PERFORM add_item_def(r.publisher_id, r.product_id, r.name, r.rarity, r.marketable);
    END LOOP;
END $$;

UPDATE admin SET password_hash = (SELECT public.crypt('admin123', public.gen_salt('bf')));
UPDATE publisher SET password_hash = (SELECT public.crypt('publisher123', public.gen_salt('bf')));

SELECT (SELECT count(*) FROM company) AS companies,
       (SELECT count(*) FROM game) AS games,
       (SELECT count(*) FROM dlc) AS dlcs,
       (SELECT count(*) FROM bundle) AS bundles,
       (SELECT count(*) FROM achievement) AS achievements,
       (SELECT count(*) FROM item_def) AS item_defs;
