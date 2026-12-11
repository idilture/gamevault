SET search_path = gamevault;

CREATE FUNCTION list_item(p_user_id bigint, p_item_id bigint, p_ask_price numeric) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE it record; v_id bigint;
BEGIN
    PERFORM assert_active_user(p_user_id);
    SELECT i.*, d.marketable INTO it
      FROM item i JOIN item_def d USING (product_id, def_no)
     WHERE i.item_id = p_item_id
       FOR UPDATE OF i;
    IF NOT FOUND OR it.owner_id <> p_user_id THEN
        RAISE EXCEPTION 'item % is not owned by user %', p_item_id, p_user_id USING ERRCODE = 'GV011';
    ELSIF NOT it.marketable THEN
        RAISE EXCEPTION 'item % is not marketable', p_item_id USING ERRCODE = 'GV011';
    ELSIF it.tradable_after > now() THEN
        RAISE EXCEPTION 'item % is not tradable before %', p_item_id, it.tradable_after USING ERRCODE = 'GV011';
    ELSIF p_ask_price IS NULL OR p_ask_price < setting('market_min_price') THEN
        RAISE EXCEPTION 'ask price must be at least %', setting('market_min_price') USING ERRCODE = 'GV011';
    ELSIF EXISTS (SELECT 1 FROM listing WHERE item_id = p_item_id AND status = 'active') THEN
        RAISE EXCEPTION 'item % already has an active listing', p_item_id USING ERRCODE = 'GV011';
    END IF;
    INSERT INTO listing (item_id, seller_id, ask_price) VALUES (p_item_id, p_user_id, p_ask_price)
    RETURNING listing_id INTO v_id;
    RETURN v_id;
END $$;

CREATE FUNCTION cancel_listing(p_user_id bigint, p_listing_id bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE l record;
BEGIN
    SELECT * INTO l FROM listing WHERE listing_id = p_listing_id FOR UPDATE;
    IF NOT FOUND OR l.seller_id <> p_user_id THEN
        RAISE EXCEPTION 'listing % is not yours', p_listing_id USING ERRCODE = 'GV014';
    END IF;
    IF l.status <> 'active' THEN
        RAISE EXCEPTION 'listing % is not active (%)', p_listing_id, l.status USING ERRCODE = 'GV010';
    END IF;
    UPDATE listing SET status = 'cancelled' WHERE listing_id = p_listing_id;
END $$;

-- Shared market purchase: p_lock = true is Method A (FOR UPDATE row locks), false is Method B (SERIALIZABLE, no locks)
CREATE FUNCTION buy_listing_core(p_listing_id bigint, p_buyer_id bigint, p_lock boolean) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE
    l record;
    v_fee_pct numeric;
    v_fee numeric(12,2);
    v_buyer_w bigint;
    v_seller_w bigint;
    v_balance numeric(12,2);
    v_transfer bigint;
BEGIN
    PERFORM gamevault.assert_active_user(p_buyer_id);

    IF p_lock THEN
        SELECT * INTO l FROM gamevault.listing WHERE listing_id = p_listing_id FOR UPDATE;
    ELSE
        SELECT * INTO l FROM gamevault.listing WHERE listing_id = p_listing_id;
    END IF;
    IF NOT FOUND OR l.status <> 'active' THEN
        RAISE EXCEPTION 'listing % is not active', p_listing_id USING ERRCODE = 'GV010';
    END IF;
    IF l.seller_id = p_buyer_id THEN
        RAISE EXCEPTION 'cannot buy your own listing' USING ERRCODE = 'GV011';
    END IF;

    v_buyer_w := gamevault.user_wallet(p_buyer_id);
    v_seller_w := gamevault.user_wallet(l.seller_id);
    IF p_lock THEN
        PERFORM gamevault.lock_wallets(ARRAY[v_buyer_w, v_seller_w, gamevault.platform_wallet()]);
    END IF;

    SELECT balance INTO v_balance FROM gamevault.wallet WHERE wallet_id = v_buyer_w;
    IF v_balance < l.ask_price THEN
        RAISE EXCEPTION 'insufficient funds: balance %, price %', v_balance, l.ask_price USING ERRCODE = 'GV002';
    END IF;

    SELECT pub.market_fee_pct INTO v_fee_pct
      FROM gamevault.item i
      JOIN gamevault.product p ON p.product_id = i.product_id
      JOIN gamevault.publisher pub ON pub.company_id = p.publisher_id
     WHERE i.item_id = l.item_id;
    v_fee := round(l.ask_price * v_fee_pct / 100, 2);

    v_transfer := nextval('gamevault.transfer_seq');
    PERFORM gamevault.post_tx(v_transfer, v_buyer_w, -l.ask_price, 'market_purchase', p_listing_id => p_listing_id);
    PERFORM gamevault.post_tx(v_transfer, v_seller_w, l.ask_price - v_fee, 'market_proceeds', p_listing_id => p_listing_id);
    IF v_fee > 0 THEN
        PERFORM gamevault.post_tx(v_transfer, gamevault.platform_wallet(), v_fee, 'market_fee', p_listing_id => p_listing_id);
    END IF;

    UPDATE gamevault.listing
       SET status = 'sold', buyer_id = p_buyer_id, sold_at = now()
     WHERE listing_id = p_listing_id;
    UPDATE gamevault.item SET owner_id = p_buyer_id WHERE item_id = l.item_id;
    RETURN v_transfer;
END $$;

CREATE FUNCTION buy_listing_lock(p_listing_id bigint, p_buyer_id bigint) RETURNS bigint
LANGUAGE sql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
    SELECT buy_listing_core(p_listing_id, p_buyer_id, true)
$$;

CREATE FUNCTION buy_listing_ssi(p_listing_id bigint, p_buyer_id bigint) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    IF current_setting('transaction_isolation') <> 'serializable' THEN
        RAISE EXCEPTION 'buy_listing_ssi must run inside a SERIALIZABLE transaction' USING ERRCODE = 'GV020';
    END IF;
    RETURN buy_listing_core(p_listing_id, p_buyer_id, false);
END $$;

-- Used by the T2 pgbench test: tries a purchase and logs the result code in market_attempt
CREATE FUNCTION try_buy_listing(p_listing_id bigint, p_buyer_id bigint, p_method text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    BEGIN
        IF p_method = 'lock' THEN
            PERFORM buy_listing_lock(p_listing_id, p_buyer_id);
        ELSIF p_method = 'ssi' THEN
            PERFORM buy_listing_ssi(p_listing_id, p_buyer_id);
        ELSE
            RAISE EXCEPTION 'method must be lock or ssi' USING ERRCODE = 'GV019';
        END IF;
    EXCEPTION WHEN OTHERS THEN
        IF SQLSTATE LIKE 'GV%' THEN
            INSERT INTO market_attempt (listing_id, buyer_id, method, result)
            VALUES (p_listing_id, p_buyer_id, p_method, SQLSTATE);
            RETURN false;
        END IF;
        RAISE;
    END;
    INSERT INTO market_attempt (listing_id, buyer_id, method, result)
    VALUES (p_listing_id, p_buyer_id, p_method, 'ok');
    RETURN true;
END $$;
