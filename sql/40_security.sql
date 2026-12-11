SET search_path = gamevault;

DO $$
DECLARE r text;
BEGIN
    FOREACH r IN ARRAY ARRAY['gv_player','gv_publisher','gv_admin'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            EXECUTE format('CREATE ROLE %I NOLOGIN', r);
        END IF;
    END LOOP;
    FOREACH r IN ARRAY ARRAY['demo_player','demo_publisher','demo_admin'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            EXECUTE format('CREATE ROLE %I LOGIN PASSWORD %L', r, 'demo');
        END IF;
    END LOOP;
END $$;

GRANT gv_player TO demo_player;
GRANT gv_publisher TO demo_publisher;
GRANT gv_admin TO demo_admin;

REVOKE ALL ON SCHEMA gamevault FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA gamevault FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA gamevault FROM PUBLIC;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA gamevault FROM PUBLIC;
ALTER DEFAULT PRIVILEGES IN SCHEMA gamevault REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

GRANT USAGE ON SCHEMA gamevault TO gv_player, gv_publisher, gv_admin;

GRANT SELECT ON v_store, v_market, v_bundle_price, v_game_review_score, v_library,
                v_achievement_rarity, v_friends, v_friends_who_own, v_recommendations,
                v_order_total, v_cart, v_inventory, v_order_detail
   TO gv_player;
GRANT EXECUTE ON FUNCTION
    register_user(text, text, date, char),
    sign_up(text, text, date, char, text), login_user(text, text), change_password(bigint, text, text),
    top_up(bigint, numeric),
    add_to_wishlist(bigint, bigint), remove_from_wishlist(bigint, bigint),
    add_to_cart(bigint, bigint), remove_from_cart(bigint, bigint),
    checkout(bigint, bigint),
    redeem_key(bigint, text),
    start_session(bigint, bigint), end_session(bigint, bigint),
    unlock_achievement(bigint, bigint, smallint),
    write_review(bigint, bigint, boolean, text),
    send_friend_request(bigint, bigint), respond_friend_request(bigint, bigint, boolean),
    block_user(bigint, bigint),
    list_item(bigint, bigint, numeric), cancel_listing(bigint, bigint),
    buy_listing_lock(bigint, bigint), buy_listing_ssi(bigint, bigint),
    try_buy_listing(bigint, bigint, text),
    request_refund(bigint, bigint, smallint)
   TO gv_player;

GRANT SELECT ON v_store, v_bundle_price, v_game_review_score, v_achievement_rarity,
                v_publisher_due, mv_sales_by_month, mv_sales_cube
   TO gv_publisher;
GRANT EXECUTE ON FUNCTION
    create_company(text, char, boolean, int, boolean, numeric),
    publish_product(bigint, text, text, numeric, date, smallint, bigint, bigint[]),
    set_developers(bigint, bigint, bigint[]), set_tags(bigint, bigint, bigint[]),
    set_platforms(bigint, bigint, text[]),
    create_discount(bigint, bigint, numeric, timestamptz, timestamptz),
    update_price(bigint, bigint, numeric),
    generate_keys(bigint, bigint, int),
    add_achievement(bigint, bigint, text),
    add_item_def(bigint, bigint, text, text, boolean),
    grant_item(bigint, bigint, smallint),
    login_publisher(text, text)
   TO gv_publisher;

GRANT SELECT ON v_user, v_store, v_market, v_order_total, v_license_playtime, v_library,
                v_publisher_due, v_wallet, v_ledger_check, v_transfer_check, v_refund_queue,
                mv_sales_by_month, mv_sales_cube
   TO gv_admin;
GRANT EXECUTE ON FUNCTION
    approve_refund(bigint, bigint), reject_refund(bigint, bigint),
    ban_user(bigint, bigint), unban_user(bigint, bigint),
    pay_publisher(bigint, bigint), refresh_reports(),
    login_admin(text, text)
   TO gv_admin;

GRANT EXECUTE ON FUNCTION input_problem(text, text, bigint, bigint), error_text(text, text), parse_birth_date(text),
    normalize_key(text), refund_reason(text), cart_total(bigint), checkout_problem(bigint)
   TO gv_player, gv_publisher, gv_admin;

-- The views the roles can read call these helpers, so the roles need EXECUTE on them
GRANT EXECUTE ON FUNCTION current_price(bigint, timestamptz), refund_problem(bigint, smallint, timestamptz),
    setting(text), user_age(date, date)
   TO gv_player, gv_publisher, gv_admin;
