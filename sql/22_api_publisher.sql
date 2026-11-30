SET search_path = gamevault;

CREATE FUNCTION create_company(p_name text, p_country char(2),
                               p_is_developer boolean, p_studio_size int,
                               p_is_publisher boolean, p_market_fee_pct numeric DEFAULT 10)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_id bigint;
BEGIN
    INSERT INTO company (name, country) VALUES (p_name, p_country) RETURNING company_id INTO v_id;
    IF p_is_developer THEN
        INSERT INTO developer (company_id, studio_size) VALUES (v_id, p_studio_size);
    END IF;
    IF p_is_publisher THEN
        INSERT INTO publisher (company_id, market_fee_pct) VALUES (v_id, coalesce(p_market_fee_pct, 10));
    END IF;
    RETURN v_id;
END $$;

CREATE FUNCTION publish_product(p_publisher_id bigint, p_title text, p_type text, p_base_price numeric,
                                p_release_date date, p_age_rating smallint,
                                p_base_game_id bigint DEFAULT NULL, p_bundle_items bigint[] DEFAULT NULL)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_id bigint;
BEGIN
    PERFORM 1 FROM publisher WHERE company_id = p_publisher_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'company % is not a publisher', p_publisher_id USING ERRCODE = 'GV014';
    END IF;
    INSERT INTO product (title, base_price, release_date, age_rating, product_type, publisher_id)
    VALUES (p_title, p_base_price, p_release_date, p_age_rating, p_type, p_publisher_id)
    RETURNING product_id INTO v_id;

    IF p_type = 'game' THEN
        INSERT INTO game (product_id) VALUES (v_id);
    ELSIF p_type = 'dlc' THEN
        IF p_base_game_id IS NULL THEN
            RAISE EXCEPTION 'a DLC needs a base game' USING ERRCODE = 'GV019';
        END IF;
        INSERT INTO dlc (product_id, base_game_id) VALUES (v_id, p_base_game_id);
    ELSIF p_type = 'bundle' THEN
        IF EXISTS (SELECT 1 FROM product WHERE product_id = ANY (p_bundle_items) AND product_type = 'bundle') THEN
            RAISE EXCEPTION 'a bundle cannot contain another bundle' USING ERRCODE = 'GV019';
        END IF;
        INSERT INTO bundle (product_id) VALUES (v_id);
        INSERT INTO bundle_item (bundle_id, product_id, item_type)
        SELECT v_id, p.product_id, p.product_type
          FROM product p WHERE p.product_id = ANY (p_bundle_items);
    END IF;
    RETURN v_id;
END $$;

CREATE FUNCTION set_developers(p_publisher_id bigint, p_product_id bigint, p_company_ids bigint[]) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    PERFORM assert_publisher_owns(p_publisher_id, p_product_id);
    DELETE FROM develops WHERE product_id = p_product_id;
    INSERT INTO develops (company_id, product_id) SELECT unnest(p_company_ids), p_product_id;
END $$;

CREATE FUNCTION set_tags(p_publisher_id bigint, p_product_id bigint, p_tag_ids bigint[]) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    PERFORM assert_publisher_owns(p_publisher_id, p_product_id);
    DELETE FROM tagged WHERE product_id = p_product_id;
    INSERT INTO tagged (product_id, tag_id) SELECT p_product_id, unnest(p_tag_ids);
END $$;

CREATE FUNCTION set_platforms(p_publisher_id bigint, p_product_id bigint, p_platforms text[]) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    PERFORM assert_publisher_owns(p_publisher_id, p_product_id);
    DELETE FROM game_platform WHERE product_id = p_product_id;
    INSERT INTO game_platform (product_id, platform) SELECT p_product_id, unnest(p_platforms);
END $$;

CREATE FUNCTION create_discount(p_publisher_id bigint, p_product_id bigint, p_percent numeric,
                                p_starts_at timestamptz, p_ends_at timestamptz) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_id bigint;
BEGIN
    PERFORM assert_publisher_owns(p_publisher_id, p_product_id);
    INSERT INTO discount (product_id, percent, starts_at, ends_at)
    VALUES (p_product_id, p_percent, p_starts_at, p_ends_at)
    RETURNING discount_id INTO v_id;
    RETURN v_id;
END $$;

CREATE FUNCTION update_price(p_publisher_id bigint, p_product_id bigint, p_new_price numeric) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    PERFORM assert_publisher_owns(p_publisher_id, p_product_id);
    UPDATE product SET base_price = p_new_price WHERE product_id = p_product_id;
END $$;

CREATE FUNCTION generate_keys(p_publisher_id bigint, p_product_id bigint, p_count int) RETURNS SETOF text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_key text; n int := 0;
BEGIN
    PERFORM assert_publisher_owns(p_publisher_id, p_product_id);
    IF (SELECT product_type FROM product WHERE product_id = p_product_id) = 'bundle' THEN
        RAISE EXCEPTION 'keys can only be generated for games and DLCs' USING ERRCODE = 'GV019';
    END IF;
    WHILE n < p_count LOOP
        v_key := random_key_code();
        INSERT INTO product_key (key_code, product_id) VALUES (v_key, p_product_id)
        ON CONFLICT DO NOTHING;
        IF FOUND THEN
            n := n + 1;
            RETURN NEXT v_key;
        END IF;
    END LOOP;
END $$;

CREATE FUNCTION add_achievement(p_publisher_id bigint, p_product_id bigint, p_name text) RETURNS smallint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_no smallint;
BEGIN
    PERFORM assert_publisher_owns(p_publisher_id, p_product_id);
    SELECT coalesce(max(ach_no), 0) + 1 INTO v_no FROM achievement WHERE product_id = p_product_id;
    INSERT INTO achievement (product_id, ach_no, name) VALUES (p_product_id, v_no, p_name);
    RETURN v_no;
END $$;

CREATE FUNCTION add_item_def(p_publisher_id bigint, p_product_id bigint, p_name text,
                             p_rarity text DEFAULT 'common', p_marketable boolean DEFAULT true) RETURNS smallint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_no smallint;
BEGIN
    PERFORM assert_publisher_owns(p_publisher_id, p_product_id);
    SELECT coalesce(max(def_no), 0) + 1 INTO v_no FROM item_def WHERE product_id = p_product_id;
    INSERT INTO item_def (product_id, def_no, name, rarity, marketable)
    VALUES (p_product_id, v_no, p_name, p_rarity, p_marketable);
    RETURN v_no;
END $$;

CREATE FUNCTION grant_item(p_user_id bigint, p_product_id bigint, p_def_no smallint) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_id bigint;
BEGIN
    PERFORM assert_active_user(p_user_id);
    IF NOT owns_product(p_user_id, p_product_id) THEN
        RAISE EXCEPTION 'user % has no active license for %', p_user_id, p_product_id USING ERRCODE = 'GV012';
    END IF;
    INSERT INTO item (owner_id, product_id, def_no) VALUES (p_user_id, p_product_id, p_def_no)
    RETURNING item_id INTO v_id;
    RETURN v_id;
END $$;
