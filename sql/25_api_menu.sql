SET search_path = gamevault;

CREATE FUNCTION parse_birth_date(p_value text) RETURNS date
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE v text := btrim(coalesce(p_value, '')); m text[];
BEGIN
    m := regexp_match(v, '^([0-9]{2})([0-9]{2})([0-9]{4})$');
    IF m IS NULL THEN
        m := regexp_match(v, '^([0-9]{1,2})[./ -]([0-9]{1,2})[./ -]([0-9]{4})$');
    END IF;
    IF m IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN make_date(m[3]::int, m[2]::int, m[1]::int);
EXCEPTION WHEN others THEN
    RETURN NULL;
END $$;

CREATE FUNCTION normalize_key(p_value text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN length(k) = 15 THEN substr(k, 1, 5) || '-' || substr(k, 6, 5) || '-' || substr(k, 11, 5) END
      FROM (SELECT regexp_replace(upper(coalesce(p_value, '')), '[^A-Z0-9]', '', 'g') AS k) x
$$;

CREATE FUNCTION refund_reason(p_problem text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE
        WHEN p_problem IS NULL THEN NULL
        WHEN p_problem LIKE 'order line not found%' THEN 'This order has no such line.'
        WHEN p_problem LIKE 'gifts%' THEN 'Gifts cannot be refunded.'
        WHEN p_problem LIKE 'licenses%' THEN 'This line has already been refunded.'
        WHEN p_problem LIKE 'older than%' THEN 'Refund period is over: the order is older than 14 days.'
        WHEN p_problem LIKE 'played%' THEN 'Cannot refund: you played ' || substring(p_problem FROM 'played ([0-9]+)') || ' minutes, the limit is 120 minutes.'
        ELSE p_problem
    END
$$;

CREATE FUNCTION cart_total(p_user_id bigint) RETURNS numeric
LANGUAGE sql STABLE AS $$
    SELECT coalesce(sum(gamevault.current_price(product_id)), 0) FROM gamevault.cart_item WHERE user_id = p_user_id
$$;

CREATE FUNCTION checkout_problem(p_user_id bigint) RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE v_total numeric := cart_total(p_user_id); v_balance numeric;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM cart_item WHERE user_id = p_user_id) THEN
        RETURN 'Your cart is empty, add a product first (4).';
    END IF;
    SELECT balance INTO v_balance FROM wallet WHERE user_id = p_user_id;
    IF v_balance < v_total THEN
        RETURN format('Insufficient balance: cart total is %s TL, your balance is %s TL. Top up %s TL more to buy (3).',
                      v_total, v_balance, v_total - v_balance);
    END IF;
    RETURN NULL;
END $$;

CREATE FUNCTION input_problem(p_field text, p_value text, p_ctx bigint DEFAULT NULL, p_ctx2 bigint DEFAULT NULL) RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
DECLARE
    v text := btrim(coalesce(p_value, ''));
    d date;
    n numeric;
    id bigint;
    p record;
    r record;
    v_age int;
    v_balance numeric;
BEGIN
    IF v = '' THEN
        IF p_field IN ('country', 'gift', 'my_item', 'my_order', 'friend_req', 'search', 'cart_remove', 'friend_resp', 'my_listing') THEN
            RETURN NULL;
        END IF;
        RETURN 'This field cannot be empty.';
    END IF;

    IF p_field IN ('product', 'cart_product', 'play_game', 'review_game', 'pub_product', 'discount_product', 'key_product',
                   'my_order', 'my_item', 'user', 'gift', 'friend_req', 'count', 'days', 'line', 'age',
                   'refund', 'publisher', 'listing', 'ban_user', 'unban_user', 'pay_publisher',
                   'cart_remove', 'friend_resp', 'my_listing') THEN
        IF v !~ '^[0-9]{1,9}$' THEN
            RETURN 'Enter a number only.';
        END IF;
        id := v::bigint;
    ELSIF p_field IN ('price', 'item_price', 'amount', 'percent') THEN
        IF v !~ '^[0-9]{1,7}(\.[0-9]{1,2})?$' THEN
            RETURN 'Enter a valid number (e.g. 49.90).';
        END IF;
        n := v::numeric;
    END IF;

    IF p_field IN ('product', 'cart_product', 'play_game', 'review_game') THEN
        SELECT * INTO p FROM product WHERE product_id = id;
        IF NOT FOUND THEN
            RETURN 'No such product, you can find the id in Search store (1).';
        END IF;
    END IF;
    IF p_ctx IS NOT NULL AND p_field IN ('cart_product', 'key') THEN
        SELECT user_age(birth_date) INTO v_age FROM app_user WHERE user_id = p_ctx;
    END IF;

    CASE p_field
    WHEN 'username' THEN
        IF length(v) NOT BETWEEN 3 AND 32 THEN
            RETURN 'Username must be between 3 and 32 characters.';
        ELSIF EXISTS (SELECT 1 FROM app_user WHERE lower(username) = lower(v)) THEN
            RETURN 'This username is taken, try another one.';
        END IF;
    WHEN 'email' THEN
        IF v !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
            RETURN 'Enter a valid email (e.g. name@mail.com).';
        ELSIF EXISTS (SELECT 1 FROM app_user WHERE lower(email) = lower(v)) THEN
            RETURN 'An account with this email already exists.';
        END IF;
    WHEN 'birth_date' THEN
        IF v !~ '^[0-9]{8}$' AND v !~ '^[0-9]{1,2}[./ -][0-9]{1,2}[./ -][0-9]{4}$' THEN
            RETURN 'Enter the date as day.month.year (e.g. 30.08.2005 or 30082005).';
        END IF;
        d := parse_birth_date(v);
        IF d IS NULL THEN
            RETURN 'This date does not exist.';
        ELSIF d > current_date THEN
            RETURN 'Birth date cannot be in the future.';
        ELSIF d <= DATE '1900-01-01' THEN
            RETURN 'Birth date must be after 1900, make sure you wrote it as day.month.year.';
        END IF;
    WHEN 'country' THEN
        IF v !~ '^[A-Za-z]{2}$' THEN
            RETURN 'Enter a two-letter country code (TR, US...) or leave it empty.';
        END IF;
    WHEN 'password' THEN
        IF length(v) < 6 THEN
            RETURN 'Password must be at least 6 characters.';
        END IF;
    WHEN 'old_password' THEN
        IF NOT password_ok((SELECT password_hash FROM app_user WHERE user_id = p_ctx), p_value) THEN
            RETURN 'Wrong password.';
        END IF;
    WHEN 'amount' THEN
        IF n <= 0 OR n > setting('topup_max') THEN
            RETURN format('Amount must be between 0 and %s TL.', setting('topup_max')::int);
        END IF;
    WHEN 'cart_product' THEN
        IF EXISTS (SELECT 1 FROM cart_item WHERE user_id = p_ctx AND product_id = id) THEN
            RETURN 'This product is already in your cart.';
        ELSIF owns_product(p_ctx, id) THEN
            RETURN format('%s is already in your library.', p.title);
        ELSIF p.product_type = 'bundle' AND NOT EXISTS (
                SELECT 1 FROM bundle_item b WHERE b.bundle_id = id AND NOT owns_product(p_ctx, b.product_id)) THEN
            RETURN 'You already own everything in this bundle.';
        ELSIF v_age < (SELECT max(age_rating) FROM product
                        WHERE product_id = id OR product_id IN (SELECT product_id FROM bundle_item WHERE bundle_id = id)) THEN
            RETURN format('%s is rated %s+, your age is %s.', p.title, p.age_rating, v_age);
        END IF;
        SELECT g.product_id, g.title INTO r
          FROM dlc JOIN product g ON g.product_id = dlc.base_game_id WHERE dlc.product_id = id;
        IF FOUND AND NOT owns_product(p_ctx, r.product_id)
           AND NOT EXISTS (SELECT 1 FROM cart_item WHERE user_id = p_ctx AND product_id = r.product_id) THEN
            RETURN format('This is a DLC, add the base game (%s, id %s) to your cart first.', r.title, r.product_id);
        END IF;
    WHEN 'cart_remove' THEN
        IF NOT EXISTS (SELECT 1 FROM cart_item WHERE user_id = p_ctx AND product_id = id) THEN
            RETURN 'This product is not in your cart.';
        END IF;
    WHEN 'gift' THEN
        IF NOT EXISTS (SELECT 1 FROM app_user WHERE user_id = id) THEN
            RETURN 'No such user.';
        ELSIF id = p_ctx THEN
            RETURN 'You cannot gift yourself, leave it empty to buy for yourself.';
        ELSIF NOT is_friend(p_ctx, id) THEN
            RETURN 'This user is not on your friend list, gifts can only be sent to friends.';
        ELSIF (SELECT status FROM app_user WHERE user_id = id) = 'banned' THEN
            RETURN 'This user is banned.';
        END IF;
    WHEN 'key' THEN
        IF normalize_key(v) IS NULL THEN
            RETURN format('A key has 15 letters/digits (dashes are optional), you entered %s.',
                          length(regexp_replace(upper(v), '[^A-Z0-9]', '', 'g')));
        END IF;
        SELECT pk.key_status, pr.product_id, pr.title, pr.age_rating INTO r
          FROM product_key pk JOIN product pr USING (product_id) WHERE pk.key_code = normalize_key(v);
        IF NOT FOUND THEN
            RETURN 'No such key.';
        ELSIF r.key_status <> 'unused' THEN
            RETURN 'This key has already been used.';
        ELSIF owns_product(p_ctx, r.product_id) THEN
            RETURN format('This key is for %s, which is already in your library.', r.title);
        ELSIF v_age < r.age_rating THEN
            RETURN format('%s is rated %s+, your age is %s.', r.title, r.age_rating, v_age);
        ELSIF EXISTS (SELECT 1 FROM dlc WHERE product_id = r.product_id AND NOT owns_product(p_ctx, base_game_id)) THEN
            RETURN 'This key is for a DLC, you need to own the base game first.';
        END IF;
    WHEN 'play_game' THEN
        IF p.product_type <> 'game' THEN
            RETURN format('%s is a %s, only games can be played.', p.title, CASE p.product_type WHEN 'dlc' THEN 'DLC' ELSE 'bundle' END);
        ELSIF NOT owns_product(p_ctx, id) THEN
            RETURN format('%s is not in your library.', p.title);
        END IF;
    WHEN 'open_close' THEN
        IF lower(v) NOT IN ('o', 'c') THEN
            RETURN 'Enter o or c.';
        END IF;
        IF EXISTS (SELECT 1 FROM play_session WHERE license_id = active_license(p_ctx, p_ctx2) AND ended_at IS NULL) THEN
            IF lower(v) = 'o' THEN
                RETURN 'You already have an open session in this game, enter c to close it.';
            END IF;
        ELSIF lower(v) = 'c' THEN
            RETURN 'There is no open session in this game, enter o to open one.';
        END IF;
    WHEN 'review_game' THEN
        IF p.product_type <> 'game' THEN
            RETURN format('%s is a %s, only games can be reviewed.', p.title, CASE p.product_type WHEN 'dlc' THEN 'DLC' ELSE 'bundle' END);
        ELSIF NOT owns_product(p_ctx, id) THEN
            RETURN format('%s is not in your library, you can only review games you own.', p.title);
        ELSIF EXISTS (SELECT 1 FROM review WHERE license_id = active_license(p_ctx, id)) THEN
            RETURN format('You already reviewed %s.', p.title);
        END IF;
    WHEN 'yes_no' THEN
        IF lower(v) NOT IN ('y', 'n') THEN
            RETURN 'Enter y or n.';
        END IF;
    WHEN 'listing' THEN
        SELECT * INTO r FROM listing WHERE listing_id = id;
        IF NOT FOUND THEN
            RETURN 'No such listing, you can see listings in Market listings (10).';
        ELSIF r.status <> 'active' THEN
            RETURN 'This listing is no longer for sale.';
        ELSIF r.seller_id = p_ctx THEN
            RETURN 'You cannot buy your own listing.';
        END IF;
        SELECT balance INTO v_balance FROM wallet WHERE user_id = p_ctx;
        IF v_balance < r.ask_price THEN
            RETURN format('Insufficient balance: the listing is %s TL, your balance is %s TL.', r.ask_price, v_balance);
        END IF;
    WHEN 'my_item' THEN
        SELECT i.owner_id, i.tradable_after, d.marketable, d.name INTO r
          FROM item i JOIN item_def d USING (product_id, def_no) WHERE i.item_id = id;
        IF NOT FOUND OR r.owner_id <> p_ctx THEN
            RETURN 'This item is not in your inventory.';
        ELSIF NOT r.marketable THEN
            RETURN format('%s cannot be sold on the market.', r.name);
        ELSIF r.tradable_after > now() THEN
            RETURN format('%s cannot be sold before %s.', r.name, to_char(r.tradable_after, 'DD.MM.YYYY HH24:MI'));
        ELSIF EXISTS (SELECT 1 FROM listing WHERE item_id = id AND status = 'active') THEN
            RETURN format('%s is already listed.', r.name);
        END IF;
    WHEN 'item_price' THEN
        IF n < setting('market_min_price') THEN
            RETURN format('Price must be at least %s TL.', setting('market_min_price'));
        END IF;
    WHEN 'my_order' THEN
        IF NOT EXISTS (SELECT 1 FROM orders WHERE order_id = id AND user_id = p_ctx) THEN
            RETURN 'You have no such order.';
        END IF;
    WHEN 'line' THEN
        IF p_ctx2 IS NOT NULL THEN
            IF refund_problem(p_ctx2, id::smallint) IS NOT NULL THEN
                RETURN refund_reason(refund_problem(p_ctx2, id::smallint));
            ELSIF EXISTS (SELECT 1 FROM refund_req WHERE order_id = p_ctx2 AND line_no = id AND status <> 'rejected') THEN
                RETURN 'You already have a refund request for this line.';
            END IF;
        ELSIF id < 1 THEN
            RETURN 'Must be at least 1.';
        END IF;
    WHEN 'friend_req' THEN
        SELECT * INTO r FROM app_user WHERE user_id = id;
        IF NOT FOUND THEN
            RETURN 'No such user.';
        ELSIF id = p_ctx THEN
            RETURN 'You cannot send a friend request to yourself.';
        ELSIF r.status = 'banned' THEN
            RETURN 'This user is banned.';
        END IF;
        SELECT * INTO r FROM friend_of
         WHERE (user_id = p_ctx AND friend_id = id) OR (user_id = id AND friend_id = p_ctx);
        IF FOUND THEN
            IF r.status = 'accepted' THEN
                RETURN 'You are already friends.';
            ELSIF r.status = 'blocked' THEN
                RETURN 'There is a block between you and this user, the request cannot be sent.';
            ELSIF r.user_id = p_ctx THEN
                RETURN 'You already sent a request to this user, waiting for a reply.';
            END IF;
        END IF;
    WHEN 'friend_resp' THEN
        IF NOT EXISTS (SELECT 1 FROM friend_of WHERE user_id = id AND friend_id = p_ctx AND status = 'pending') THEN
            RETURN 'There is no pending request from this user.';
        END IF;
    WHEN 'my_listing' THEN
        SELECT * INTO r FROM listing WHERE listing_id = id;
        IF NOT FOUND OR r.seller_id <> p_ctx THEN
            RETURN 'You have no such listing.';
        ELSIF r.status <> 'active' THEN
            RETURN format('This listing is no longer active (%s).', r.status);
        END IF;
    WHEN 'title' THEN
        IF length(v) > 200 THEN
            RETURN 'Title can be at most 200 characters.';
        ELSIF EXISTS (SELECT 1 FROM product WHERE lower(title) = lower(v)) THEN
            RETURN 'A product with this title already exists.';
        END IF;
    WHEN 'age' THEN
        IF id NOT IN (0, 3, 7, 12, 16, 18) THEN
            RETURN 'Age rating must be 0, 3, 7, 12, 16 or 18.';
        END IF;
    WHEN 'pub_product', 'discount_product', 'key_product' THEN
        SELECT * INTO p FROM product WHERE product_id = id AND publisher_id = p_ctx;
        IF NOT FOUND THEN
            RETURN 'This product is not in your catalog, you can see the ids in My products (1).';
        ELSIF p_field = 'key_product' AND p.product_type = 'bundle' THEN
            RETURN 'Keys cannot be generated for bundles, only for games and DLCs.';
        ELSIF p_field = 'discount_product' THEN
            SELECT * INTO r FROM discount WHERE product_id = id AND ends_at > now() ORDER BY starts_at LIMIT 1;
            IF FOUND THEN
                RETURN format('%s already has a discount running until %s.', p.title, to_char(r.ends_at, 'DD.MM.YYYY'));
            END IF;
        END IF;
    WHEN 'percent' THEN
        IF n <= 0 OR n >= 100 THEN
            RETURN 'Discount must be between 0 and 100.';
        END IF;
    WHEN 'days' THEN
        IF id < 1 OR id > 365 THEN
            RETURN 'Duration must be between 1 and 365 days.';
        END IF;
    WHEN 'count' THEN
        IF id < 1 OR id > 100 THEN
            RETURN 'You can generate between 1 and 100 keys at a time.';
        END IF;
    WHEN 'refund' THEN
        SELECT * INTO r FROM refund_req WHERE refund_id = id;
        IF NOT FOUND THEN
            RETURN 'No such refund request, you can see pending ones with 1.';
        ELSIF r.status <> 'pending' THEN
            RETURN format('This request is already closed (%s).', r.status);
        END IF;
    WHEN 'ban_user', 'unban_user', 'user' THEN
        SELECT * INTO r FROM app_user WHERE user_id = id;
        IF NOT FOUND THEN
            RETURN 'No such user.';
        ELSIF p_field = 'ban_user' AND r.status = 'banned' THEN
            RETURN format('%s is already banned.', r.username);
        ELSIF p_field = 'unban_user' AND r.status <> 'banned' THEN
            RETURN format('%s is not banned.', r.username);
        END IF;
    WHEN 'pay_publisher', 'publisher' THEN
        SELECT * INTO r FROM v_publisher_due WHERE publisher_id = id;
        IF NOT FOUND THEN
            RETURN 'No such publisher.';
        ELSIF p_field = 'pay_publisher' AND r.due <= 0 THEN
            RETURN format('Nothing is due to %s.', r.name);
        ELSIF p_field = 'pay_publisher' AND (SELECT balance FROM wallet WHERE owner_kind = 'platform') < r.due THEN
            RETURN 'The platform wallet does not have enough money for this payout.';
        END IF;
    ELSE
        NULL;
    END CASE;
    RETURN NULL;
END $$;

CREATE FUNCTION error_text(p_code text, p_message text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE
        WHEN p_code = 'GV001' AND p_message LIKE '%banned%' THEN 'This account is banned.'
        WHEN p_code = 'GV001' THEN 'User not found or account is not active.'
        WHEN p_code = 'GV002' THEN 'Insufficient balance.'
        WHEN p_code = 'GV003' THEN 'Your cart is empty.'
        WHEN p_code = 'GV004' THEN 'You already own this product.'
        WHEN p_code = 'GV005' THEN 'The age rating does not allow this product.'
        WHEN p_code = 'GV006' THEN 'Gifts can only be sent to friends.'
        WHEN p_code = 'GV007' THEN 'The key is invalid or already used.'
        WHEN p_code = 'GV008' AND p_message LIKE '%older than%' THEN 'Cannot refund: the order is older than 14 days.'
        WHEN p_code = 'GV008' AND p_message LIKE '%played%' THEN 'Cannot refund: the game was played for more than 120 minutes.'
        WHEN p_code = 'GV008' AND p_message LIKE '%gift%' THEN 'Gifts cannot be refunded.'
        WHEN p_code = 'GV008' AND p_message LIKE '%already exists%' THEN 'There is already a refund request for this product.'
        WHEN p_code = 'GV008' AND p_message LIKE '%not pending%' THEN 'This request is no longer pending.'
        WHEN p_code = 'GV008' THEN 'This order does not meet the refund rules.'
        WHEN p_code = 'GV009' THEN 'Nothing is due to this publisher.'
        WHEN p_code = 'GV010' THEN 'This listing is no longer for sale.'
        WHEN p_code = 'GV011' AND p_message LIKE '%not marketable%' THEN 'This item cannot be sold on the market.'
        WHEN p_code = 'GV011' AND p_message LIKE '%not owned%' THEN 'This item is not yours.'
        WHEN p_code = 'GV011' AND p_message LIKE '%at least%' THEN 'Price must be at least ' || setting('market_min_price')::text || ' TL.'
        WHEN p_code = 'GV011' AND p_message LIKE '%active listing%' THEN 'This item is already listed.'
        WHEN p_code = 'GV011' AND p_message LIKE '%own listing%' THEN 'You cannot buy your own listing.'
        WHEN p_code = 'GV011' THEN 'This action does not meet the market rules.'
        WHEN p_code = 'GV012' THEN 'This needs an active license for the game.'
        WHEN p_code = 'GV013' THEN 'You need to buy the base game first.'
        WHEN p_code = 'GV014' THEN 'You are not allowed to do this.'
        WHEN p_code = 'GV015' THEN 'A wallet rule was violated.'
        WHEN p_code = 'GV016' THEN 'The product does not meet the rules.'
        WHEN p_code = 'GV017' AND p_message LIKE '%already open%' THEN 'You already have an open session in this game.'
        WHEN p_code = 'GV017' THEN 'There is no open session.'
        WHEN p_code = 'GV018' AND p_message LIKE '%no pending%' THEN 'There is no pending friend request.'
        WHEN p_code = 'GV018' AND p_message LIKE '%already exists%' THEN 'There is already a friendship record with this user.'
        WHEN p_code = 'GV018' THEN 'You cannot send a friend request to yourself.'
        WHEN p_code = 'GV019' AND p_message LIKE '%password%' THEN 'Password must be at least 6 characters.'
        WHEN p_code = 'GV019' AND p_message LIKE '%top-up%' THEN 'The top-up amount is not allowed.'
        WHEN p_code = 'GV019' AND p_message LIKE '%keys%' THEN 'Keys can only be generated for games and DLCs.'
        WHEN p_code = 'GV019' THEN 'Invalid value.'
        WHEN p_code = 'GV020' THEN 'This purchase method needs a SERIALIZABLE transaction.'
        WHEN p_code = 'GV021' THEN 'You already reviewed this game.'
        WHEN p_code = 'GV022' AND p_message = 'wrong password' THEN 'Wrong password.'
        WHEN p_code = 'GV022' THEN 'Wrong login details.'
        WHEN p_code = '23505' THEN 'This record already exists.'
        WHEN p_code = '23514' THEN 'The value does not meet the rules.'
        WHEN p_code = '23P01' THEN 'There is an overlapping record for the same dates.'
        WHEN p_code = '23502' THEN 'A required field was left empty.'
        WHEN p_code = '23503' THEN 'The related record was not found.'
        WHEN p_code IN ('22P02', '22007', '22008', '22003') THEN 'The value has the wrong format.'
        ELSE p_message
    END
$$;
