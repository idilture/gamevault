SET search_path = gamevault;

CREATE FUNCTION assert_active_user(p_user_id bigint) RETURNS void
LANGUAGE plpgsql STABLE AS $$
BEGIN
    PERFORM 1 FROM gamevault.app_user WHERE user_id = p_user_id AND status = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'user % not found or not active', p_user_id USING ERRCODE = 'GV001';
    END IF;
END $$;

CREATE FUNCTION assert_admin(p_admin_id bigint) RETURNS void
LANGUAGE plpgsql STABLE AS $$
BEGIN
    PERFORM 1 FROM gamevault.admin WHERE admin_id = p_admin_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'admin % not found', p_admin_id USING ERRCODE = 'GV014';
    END IF;
END $$;

CREATE FUNCTION assert_publisher_owns(p_publisher_id bigint, p_product_id bigint) RETURNS void
LANGUAGE plpgsql STABLE AS $$
BEGIN
    PERFORM 1 FROM gamevault.product WHERE product_id = p_product_id AND publisher_id = p_publisher_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'product % does not belong to publisher %', p_product_id, p_publisher_id
            USING ERRCODE = 'GV014';
    END IF;
END $$;

CREATE FUNCTION user_age(p_birth_date date, p_at date DEFAULT current_date) RETURNS int
LANGUAGE sql IMMUTABLE AS $$
    SELECT extract(year FROM age(p_at, p_birth_date))::int
$$;

CREATE FUNCTION user_wallet(p_user_id bigint) RETURNS bigint
LANGUAGE sql STABLE AS $$ SELECT wallet_id FROM gamevault.wallet WHERE user_id = p_user_id $$;

CREATE FUNCTION publisher_wallet(p_company_id bigint) RETURNS bigint
LANGUAGE sql STABLE AS $$ SELECT wallet_id FROM gamevault.wallet WHERE company_id = p_company_id $$;

CREATE FUNCTION platform_wallet() RETURNS bigint
LANGUAGE sql STABLE AS $$ SELECT wallet_id FROM gamevault.wallet WHERE owner_kind = 'platform' $$;

-- Locks wallets in ascending wallet_id order and the platform wallet last, so two transactions cannot deadlock
CREATE FUNCTION lock_wallets(p_wallet_ids bigint[]) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM gamevault.wallet
     WHERE wallet_id = ANY (p_wallet_ids) AND owner_kind <> 'platform'
     ORDER BY wallet_id
       FOR UPDATE;
    PERFORM 1 FROM gamevault.wallet
     WHERE wallet_id = ANY (p_wallet_ids) AND owner_kind = 'platform'
       FOR UPDATE;
END $$;

CREATE FUNCTION current_price(p_product_id bigint, p_at timestamptz DEFAULT now()) RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
    SELECT round(p.base_price * (1 - coalesce(d.percent, 0) / 100), 2)
      FROM gamevault.product p
      LEFT JOIN gamevault.discount d
             ON d.product_id = p.product_id
            AND p_at >= d.starts_at AND p_at < d.ends_at
     WHERE p.product_id = p_product_id
$$;

CREATE FUNCTION is_friend(p_a bigint, p_b bigint) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM gamevault.friend_of
                    WHERE status = 'accepted'
                      AND ((user_id = p_a AND friend_id = p_b) OR (user_id = p_b AND friend_id = p_a)))
$$;

CREATE FUNCTION active_license(p_user_id bigint, p_product_id bigint) RETURNS bigint
LANGUAGE sql STABLE AS $$
    SELECT license_id FROM gamevault.license
     WHERE user_id = p_user_id AND product_id = p_product_id AND status = 'active'
$$;

CREATE FUNCTION owns_product(p_user_id bigint, p_product_id bigint) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM gamevault.license
                    WHERE user_id = p_user_id AND product_id = p_product_id AND status = 'active')
$$;

CREATE FUNCTION license_playtime_min(p_license_id bigint) RETURNS int
LANGUAGE sql STABLE AS $$
    SELECT coalesce(floor(sum(extract(epoch FROM (ended_at - started_at))) / 60), 0)::int
      FROM gamevault.play_session
     WHERE license_id = p_license_id AND ended_at IS NOT NULL
$$;

CREATE FUNCTION refund_problem(p_order_id bigint, p_line_no smallint, p_at timestamptz DEFAULT now())
RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE
    v_created timestamptz;
    v_gift bigint;
    v_active int;
    v_total int;
    v_play int;
BEGIN
    SELECT o.created_at, ol.gift_to INTO v_created, v_gift
      FROM gamevault.order_line ol JOIN gamevault.orders o USING (order_id)
     WHERE ol.order_id = p_order_id AND ol.line_no = p_line_no;
    IF NOT FOUND THEN RETURN 'order line not found'; END IF;
    IF v_gift IS NOT NULL THEN RETURN 'gifts cannot be refunded'; END IF;

    SELECT count(*) FILTER (WHERE status = 'active'), count(*),
           coalesce(sum(gamevault.license_playtime_min(license_id)), 0)
      INTO v_active, v_total, v_play
      FROM gamevault.license WHERE order_id = p_order_id AND line_no = p_line_no;
    IF v_total = 0 OR v_active < v_total THEN RETURN 'licenses of this line are not all active'; END IF;

    IF v_created + make_interval(days => gamevault.setting('refund_max_days')::int) < p_at THEN
        RETURN format('older than %s days', gamevault.setting('refund_max_days'));
    END IF;
    IF v_play >= gamevault.setting('refund_max_playtime_min') THEN
        RETURN format('played %s min (limit %s)', v_play, gamevault.setting('refund_max_playtime_min'));
    END IF;
    RETURN NULL;
END $$;

CREATE FUNCTION post_tx(p_transfer_id bigint, p_wallet_id bigint, p_amount numeric, p_type text,
                        p_order_id bigint DEFAULT NULL, p_refund_id bigint DEFAULT NULL,
                        p_listing_id bigint DEFAULT NULL) RETURNS void
LANGUAGE sql AS $$
    INSERT INTO gamevault.wallet_tx (transfer_id, wallet_id, amount, tx_type, order_id, refund_id, listing_id)
    VALUES (p_transfer_id, p_wallet_id, p_amount, p_type, p_order_id, p_refund_id, p_listing_id)
$$;

CREATE FUNCTION random_key_code() RETURNS text
LANGUAGE sql VOLATILE AS $$
    SELECT string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1)
                      || CASE WHEN i IN (5, 10) THEN '-' ELSE '' END, '' ORDER BY i)
      FROM generate_series(1, 15) AS i
$$;
