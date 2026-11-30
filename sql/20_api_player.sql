SET search_path = gamevault;

CREATE FUNCTION register_user(p_username text, p_email text, p_birth_date date, p_country char(2) DEFAULT NULL)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_id bigint;
BEGIN
    INSERT INTO app_user (username, email, birth_date, country)
    VALUES (p_username, p_email, p_birth_date, p_country)
    RETURNING user_id INTO v_id;
    RETURN v_id;
END $$;

CREATE FUNCTION top_up(p_user_id bigint, p_amount numeric) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_transfer bigint; v_wallet bigint;
BEGIN
    PERFORM assert_active_user(p_user_id);
    IF p_amount IS NULL OR p_amount <= 0 OR p_amount > setting('topup_max') THEN
        RAISE EXCEPTION 'top-up amount must be in (0, %]', setting('topup_max') USING ERRCODE = 'GV019';
    END IF;
    v_wallet := user_wallet(p_user_id);
    PERFORM lock_wallets(ARRAY[v_wallet]);
    v_transfer := nextval('transfer_seq');
    PERFORM post_tx(v_transfer, v_wallet, p_amount, 'topup');
    RETURN v_transfer;
END $$;

CREATE FUNCTION add_to_wishlist(p_user_id bigint, p_product_id bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    PERFORM assert_active_user(p_user_id);
    INSERT INTO wishlist (user_id, product_id) VALUES (p_user_id, p_product_id)
    ON CONFLICT DO NOTHING;
END $$;

CREATE FUNCTION remove_from_wishlist(p_user_id bigint, p_product_id bigint) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
    DELETE FROM wishlist WHERE user_id = p_user_id AND product_id = p_product_id
$$;

CREATE FUNCTION add_to_cart(p_user_id bigint, p_product_id bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_type text;
BEGIN
    PERFORM assert_active_user(p_user_id);
    SELECT product_type INTO v_type FROM product WHERE product_id = p_product_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'product % not found', p_product_id USING ERRCODE = 'GV019';
    END IF;
    IF owns_product(p_user_id, p_product_id)
       OR (v_type = 'bundle' AND NOT EXISTS (
               SELECT 1 FROM bundle_item b
                WHERE b.bundle_id = p_product_id AND NOT owns_product(p_user_id, b.product_id))) THEN
        RAISE EXCEPTION 'user % already owns product %', p_user_id, p_product_id USING ERRCODE = 'GV004';
    END IF;
    INSERT INTO cart_item (user_id, product_id) VALUES (p_user_id, p_product_id)
    ON CONFLICT DO NOTHING;
END $$;

CREATE FUNCTION remove_from_cart(p_user_id bigint, p_product_id bigint) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
    DELETE FROM cart_item WHERE user_id = p_user_id AND product_id = p_product_id
$$;

CREATE FUNCTION checkout(p_user_id bigint, p_gift_to bigint DEFAULT NULL) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE
    v_recipient bigint := coalesce(p_gift_to, p_user_id);
    v_buyer_wal bigint;
    v_order bigint;
    v_line smallint := 0;
    v_total numeric(12,2) := 0;
    v_price numeric(12,2);
    v_age int;
    v_members bigint[];
    v_grant bigint[];
    v_all_prod bigint[] := '{}';
    v_all_line smallint[] := '{}';
    v_balance numeric(12,2);
    v_transfer bigint;
    r record;
    i int;
BEGIN
    PERFORM assert_active_user(p_user_id);

    v_buyer_wal := user_wallet(p_user_id);
    PERFORM lock_wallets(ARRAY[v_buyer_wal, platform_wallet()]);

    IF NOT EXISTS (SELECT 1 FROM cart_item WHERE user_id = p_user_id) THEN
        RAISE EXCEPTION 'cart of user % is empty', p_user_id USING ERRCODE = 'GV003';
    END IF;

    IF p_gift_to IS NOT NULL THEN
        IF p_gift_to = p_user_id THEN
            RAISE EXCEPTION 'cannot gift to yourself' USING ERRCODE = 'GV006';
        END IF;
        PERFORM assert_active_user(p_gift_to);
        IF NOT is_friend(p_user_id, p_gift_to) THEN
            RAISE EXCEPTION 'user % is not a friend of %', p_gift_to, p_user_id USING ERRCODE = 'GV006';
        END IF;
    END IF;

    SELECT user_age(birth_date) INTO v_age FROM app_user WHERE user_id = v_recipient;

    INSERT INTO orders (user_id) VALUES (p_user_id) RETURNING order_id INTO v_order;

    FOR r IN SELECT p.product_id, p.product_type, p.age_rating
               FROM cart_item c JOIN product p USING (product_id)
              WHERE c.user_id = p_user_id
              ORDER BY p.product_id
    LOOP
        IF r.product_type = 'bundle' THEN
            v_members := ARRAY(SELECT product_id FROM bundle_item WHERE bundle_id = r.product_id ORDER BY product_id);
        ELSE
            v_members := ARRAY[r.product_id];
        END IF;
        v_grant := ARRAY(SELECT m FROM unnest(v_members) AS m
                          WHERE NOT owns_product(v_recipient, m) AND m <> ALL (v_all_prod));
        IF cardinality(v_grant) = 0 THEN
            RAISE EXCEPTION 'user % already owns product %', v_recipient, r.product_id USING ERRCODE = 'GV004';
        END IF;

        IF v_age < (SELECT max(age_rating) FROM product
                     WHERE product_id = r.product_id OR product_id = ANY (v_members)) THEN
            RAISE EXCEPTION 'user % (age %) is too young for product %', v_recipient, v_age, r.product_id
                USING ERRCODE = 'GV005';
        END IF;

        v_line := v_line + 1;
        v_price := current_price(r.product_id);
        v_total := v_total + v_price;
        INSERT INTO order_line (order_id, line_no, product_id, unit_price, gift_to)
        VALUES (v_order, v_line, r.product_id, v_price, p_gift_to);

        FOR i IN 1 .. cardinality(v_grant) LOOP
            v_all_prod := v_all_prod || v_grant[i];
            v_all_line := v_all_line || v_line;
        END LOOP;
    END LOOP;

    SELECT d.product_id INTO i
      FROM dlc d
     WHERE d.product_id = ANY (v_all_prod)
       AND NOT owns_product(v_recipient, d.base_game_id)
       AND d.base_game_id <> ALL (v_all_prod)
     LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'DLC % requires its base game', i USING ERRCODE = 'GV013';
    END IF;

    SELECT balance INTO v_balance FROM wallet WHERE wallet_id = v_buyer_wal;
    IF v_balance < v_total THEN
        RAISE EXCEPTION 'insufficient funds: balance %, total %', v_balance, v_total USING ERRCODE = 'GV002';
    END IF;

    IF v_total > 0 THEN
        v_transfer := nextval('transfer_seq');
        PERFORM post_tx(v_transfer, v_buyer_wal, -v_total, 'purchase', v_order);
        PERFORM post_tx(v_transfer, platform_wallet(), v_total, 'sale_income', v_order);
    END IF;

    FOR r IN SELECT g.pid, g.ln
               FROM unnest(v_all_prod, v_all_line) AS g(pid, ln)
               JOIN product p ON p.product_id = g.pid
              ORDER BY (p.product_type = 'dlc'), g.pid
    LOOP
        INSERT INTO license (user_id, product_id, order_id, line_no)
        VALUES (v_recipient, r.pid, v_order, r.ln);
    END LOOP;

    DELETE FROM cart_item WHERE user_id = p_user_id;
    DELETE FROM wishlist WHERE user_id = v_recipient
                            AND product_id IN (SELECT product_id FROM order_line WHERE order_id = v_order);
    RETURN v_order;
END $$;

CREATE FUNCTION redeem_key(p_user_id bigint, p_key_code text) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE k record; v_license bigint; v_base bigint;
BEGIN
    PERFORM assert_active_user(p_user_id);
    SELECT pk.*, p.age_rating INTO k
      FROM product_key pk JOIN product p USING (product_id)
     WHERE pk.key_code = upper(p_key_code)
       FOR UPDATE OF pk;
    IF NOT FOUND OR k.key_status <> 'unused' THEN
        RAISE EXCEPTION 'key % is invalid or already used', p_key_code USING ERRCODE = 'GV007';
    END IF;
    IF owns_product(p_user_id, k.product_id) THEN
        RAISE EXCEPTION 'user % already owns product %', p_user_id, k.product_id USING ERRCODE = 'GV004';
    END IF;
    IF (SELECT user_age(birth_date) FROM app_user WHERE user_id = p_user_id) < k.age_rating THEN
        RAISE EXCEPTION 'user % is too young for product %', p_user_id, k.product_id USING ERRCODE = 'GV005';
    END IF;
    SELECT base_game_id INTO v_base FROM dlc WHERE product_id = k.product_id;
    IF FOUND AND NOT owns_product(p_user_id, v_base) THEN
        RAISE EXCEPTION 'DLC % requires base game %', k.product_id, v_base USING ERRCODE = 'GV013';
    END IF;

    UPDATE product_key SET key_status = 'redeemed' WHERE key_code = k.key_code;
    INSERT INTO license (user_id, product_id, key_code)
    VALUES (p_user_id, k.product_id, k.key_code)
    RETURNING license_id INTO v_license;
    RETURN v_license;
END $$;

CREATE FUNCTION start_session(p_user_id bigint, p_product_id bigint) RETURNS timestamptz
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_license bigint; v_start timestamptz := clock_timestamp();
BEGIN
    PERFORM assert_active_user(p_user_id);
    v_license := active_license(p_user_id, p_product_id);
    IF v_license IS NULL THEN
        RAISE EXCEPTION 'user % has no active license for %', p_user_id, p_product_id USING ERRCODE = 'GV012';
    END IF;
    IF EXISTS (SELECT 1 FROM play_session WHERE license_id = v_license AND ended_at IS NULL) THEN
        RAISE EXCEPTION 'a session is already open' USING ERRCODE = 'GV017';
    END IF;
    INSERT INTO play_session (license_id, started_at) VALUES (v_license, v_start);
    RETURN v_start;
END $$;

CREATE FUNCTION end_session(p_user_id bigint, p_product_id bigint) RETURNS interval
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_license bigint; v_len interval;
BEGIN
    v_license := active_license(p_user_id, p_product_id);
    UPDATE play_session SET ended_at = clock_timestamp()
     WHERE license_id = v_license AND ended_at IS NULL
    RETURNING ended_at - started_at INTO v_len;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'no open session' USING ERRCODE = 'GV017';
    END IF;
    RETURN v_len;
END $$;

CREATE FUNCTION unlock_achievement(p_user_id bigint, p_product_id bigint, p_ach_no smallint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_license bigint;
BEGIN
    PERFORM assert_active_user(p_user_id);
    v_license := active_license(p_user_id, p_product_id);
    IF v_license IS NULL THEN
        RAISE EXCEPTION 'user % has no active license for %', p_user_id, p_product_id USING ERRCODE = 'GV012';
    END IF;
    INSERT INTO unlock (license_id, product_id, ach_no) VALUES (v_license, p_product_id, p_ach_no)
    ON CONFLICT DO NOTHING;
END $$;

CREATE FUNCTION write_review(p_user_id bigint, p_product_id bigint, p_recommended boolean, p_body text DEFAULT NULL)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_license bigint; v_id bigint;
BEGIN
    PERFORM assert_active_user(p_user_id);
    v_license := active_license(p_user_id, p_product_id);
    IF v_license IS NULL THEN
        RAISE EXCEPTION 'user % has no active license for %', p_user_id, p_product_id USING ERRCODE = 'GV012';
    END IF;
    IF EXISTS (SELECT 1 FROM review WHERE license_id = v_license) THEN
        RAISE EXCEPTION 'review already written for this license' USING ERRCODE = 'GV021';
    END IF;
    INSERT INTO review (license_id, recommended, body)
    VALUES (v_license, p_recommended, p_body)
    RETURNING review_id INTO v_id;
    RETURN v_id;
END $$;

CREATE FUNCTION send_friend_request(p_from bigint, p_to bigint) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE f record;
BEGIN
    PERFORM assert_active_user(p_from);
    PERFORM assert_active_user(p_to);
    IF p_from = p_to THEN
        RAISE EXCEPTION 'cannot befriend yourself' USING ERRCODE = 'GV018';
    END IF;
    SELECT * INTO f FROM friend_of
     WHERE (user_id = p_from AND friend_id = p_to) OR (user_id = p_to AND friend_id = p_from)
       FOR UPDATE;
    IF NOT FOUND THEN
        INSERT INTO friend_of (user_id, friend_id) VALUES (p_from, p_to);
        RETURN 'pending';
    ELSIF f.status = 'pending' AND f.user_id = p_to THEN
        UPDATE friend_of SET status = 'accepted', since = now()
         WHERE user_id = p_to AND friend_id = p_from;
        RETURN 'accepted';
    END IF;
    RAISE EXCEPTION 'relationship already exists (%)', f.status USING ERRCODE = 'GV018';
END $$;

CREATE FUNCTION respond_friend_request(p_user_id bigint, p_other bigint, p_accept boolean) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    PERFORM assert_active_user(p_user_id);
    IF p_accept THEN
        UPDATE friend_of SET status = 'accepted', since = now()
         WHERE user_id = p_other AND friend_id = p_user_id AND status = 'pending';
    ELSE
        DELETE FROM friend_of
         WHERE user_id = p_other AND friend_id = p_user_id AND status = 'pending';
    END IF;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'no pending request from % to %', p_other, p_user_id USING ERRCODE = 'GV018';
    END IF;
    RETURN CASE WHEN p_accept THEN 'accepted' ELSE 'declined' END;
END $$;

CREATE FUNCTION block_user(p_user_id bigint, p_other bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    PERFORM assert_active_user(p_user_id);
    IF p_user_id = p_other THEN
        RAISE EXCEPTION 'cannot block yourself' USING ERRCODE = 'GV018';
    END IF;
    DELETE FROM friend_of
     WHERE (user_id = p_user_id AND friend_id = p_other) OR (user_id = p_other AND friend_id = p_user_id);
    INSERT INTO friend_of (user_id, friend_id, status) VALUES (p_user_id, p_other, 'blocked');
END $$;

CREATE FUNCTION request_refund(p_user_id bigint, p_order_id bigint, p_line_no smallint) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_problem text; v_id bigint;
BEGIN
    PERFORM assert_active_user(p_user_id);
    PERFORM 1 FROM orders WHERE order_id = p_order_id AND user_id = p_user_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'order % does not belong to user %', p_order_id, p_user_id USING ERRCODE = 'GV008';
    END IF;
    v_problem := refund_problem(p_order_id, p_line_no, now());
    IF v_problem IS NOT NULL THEN
        RAISE EXCEPTION 'refund not allowed: %', v_problem USING ERRCODE = 'GV008';
    END IF;
    IF EXISTS (SELECT 1 FROM refund_req WHERE order_id = p_order_id AND line_no = p_line_no
                                          AND status <> 'rejected') THEN
        RAISE EXCEPTION 'refund not allowed: a request already exists' USING ERRCODE = 'GV008';
    END IF;
    INSERT INTO refund_req (order_id, line_no) VALUES (p_order_id, p_line_no)
    RETURNING refund_id INTO v_id;
    RETURN v_id;
END $$;
