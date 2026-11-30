SET search_path = gamevault;

CREATE FUNCTION create_admin(p_name text, p_email text, p_level smallint DEFAULT 1) RETURNS bigint
LANGUAGE sql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
    INSERT INTO admin (name, email, admin_level) VALUES (p_name, p_email, p_level) RETURNING admin_id
$$;

CREATE FUNCTION approve_refund(p_admin_id bigint, p_refund_id bigint) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE
    rq record;
    v_user bigint;
    v_amount numeric(12,2);
    v_problem text;
    v_user_w bigint;
    v_transfer bigint;
BEGIN
    PERFORM assert_admin(p_admin_id);
    SELECT * INTO rq FROM refund_req WHERE refund_id = p_refund_id FOR UPDATE;
    IF NOT FOUND OR rq.status <> 'pending' THEN
        RAISE EXCEPTION 'refund % is not pending', p_refund_id USING ERRCODE = 'GV008';
    END IF;

    SELECT o.user_id, ol.unit_price INTO v_user, v_amount
      FROM orders o JOIN order_line ol USING (order_id)
     WHERE ol.order_id = rq.order_id AND ol.line_no = rq.line_no
       FOR UPDATE OF o;

    v_problem := refund_problem(rq.order_id, rq.line_no, rq.requested_at);
    IF v_problem IS NOT NULL THEN
        RAISE EXCEPTION 'refund not allowed: %', v_problem USING ERRCODE = 'GV008';
    END IF;

    v_user_w := user_wallet(v_user);
    PERFORM lock_wallets(ARRAY[v_user_w, platform_wallet()]);

    UPDATE refund_req SET status = 'approved', admin_id = p_admin_id, decided_at = now()
     WHERE refund_id = p_refund_id;

    IF v_amount > 0 THEN
        v_transfer := nextval('transfer_seq');
        PERFORM post_tx(v_transfer, platform_wallet(), -v_amount, 'refund', rq.order_id, p_refund_id);
        PERFORM post_tx(v_transfer, v_user_w, v_amount, 'refund', rq.order_id, p_refund_id);
    END IF;

    UPDATE license SET status = 'revoked'
     WHERE order_id = rq.order_id AND line_no = rq.line_no AND status = 'active';

    UPDATE orders o
       SET status = CASE WHEN NOT EXISTS (
                             SELECT 1 FROM order_line ol
                              WHERE ol.order_id = o.order_id
                                AND NOT EXISTS (SELECT 1 FROM refund_req r
                                                 WHERE r.order_id = ol.order_id AND r.line_no = ol.line_no
                                                   AND r.status = 'approved'))
                         THEN 'refunded' ELSE 'partially_refunded' END
     WHERE o.order_id = rq.order_id;
    RETURN v_transfer;
END $$;

CREATE FUNCTION reject_refund(p_admin_id bigint, p_refund_id bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    PERFORM assert_admin(p_admin_id);
    UPDATE refund_req SET status = 'rejected', admin_id = p_admin_id, decided_at = now()
     WHERE refund_id = p_refund_id AND status = 'pending';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'refund % is not pending', p_refund_id USING ERRCODE = 'GV008';
    END IF;
END $$;

CREATE FUNCTION ban_user(p_admin_id bigint, p_user_id bigint) RETURNS int
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_cancelled int;
BEGIN
    PERFORM assert_admin(p_admin_id);
    UPDATE app_user SET status = 'banned' WHERE user_id = p_user_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'user % not found', p_user_id USING ERRCODE = 'GV001';
    END IF;
    UPDATE listing SET status = 'cancelled' WHERE seller_id = p_user_id AND status = 'active';
    GET DIAGNOSTICS v_cancelled = ROW_COUNT;
    RETURN v_cancelled;
END $$;

CREATE FUNCTION unban_user(p_admin_id bigint, p_user_id bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    PERFORM assert_admin(p_admin_id);
    UPDATE app_user SET status = 'active' WHERE user_id = p_user_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'user % not found', p_user_id USING ERRCODE = 'GV001';
    END IF;
END $$;

CREATE FUNCTION pay_publisher(p_admin_id bigint, p_publisher_id bigint) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_pub_w bigint; v_due numeric(12,2); v_plat numeric(12,2); v_transfer bigint;
BEGIN
    PERFORM assert_admin(p_admin_id);
    v_pub_w := publisher_wallet(p_publisher_id);
    IF v_pub_w IS NULL THEN
        RAISE EXCEPTION 'company % is not a publisher', p_publisher_id USING ERRCODE = 'GV014';
    END IF;
    PERFORM lock_wallets(ARRAY[v_pub_w, platform_wallet()]);

    SELECT due INTO v_due FROM v_publisher_due WHERE publisher_id = p_publisher_id;
    IF coalesce(v_due, 0) <= 0 THEN
        RAISE EXCEPTION 'nothing to pay to publisher %', p_publisher_id USING ERRCODE = 'GV009';
    END IF;
    SELECT balance INTO v_plat FROM wallet WHERE wallet_id = platform_wallet();
    IF v_plat < v_due THEN
        RAISE EXCEPTION 'platform balance % is lower than due %', v_plat, v_due USING ERRCODE = 'GV002';
    END IF;

    v_transfer := nextval('transfer_seq');
    PERFORM post_tx(v_transfer, platform_wallet(), -v_due, 'payout');
    PERFORM post_tx(v_transfer, v_pub_w, v_due, 'payout');
    RETURN v_transfer;
END $$;
