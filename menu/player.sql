\echo ''
\echo '---------------- Player menu ----------------'
SELECT username || '  |  balance: ' || balance || ' TL  |  cart: ' || cart_total(user_id) || ' TL  |  age: ' || age AS "session"
  FROM v_user WHERE user_id = :'uid'::bigint;
\echo '  1) Search store             9) Write a review'
\echo '  2) My library              10) Market listings'
\echo '  3) Top up balance          11) Buy from market'
\echo '  4) Add to cart             12) My inventory / sell item'
\echo '  5) Show cart / remove      13) My orders / request refund'
\echo '  6) Checkout                14) Friends / requests'
\echo '  7) Redeem key              15) My recommendations'
\echo '  8) Play (open/close)       16) Change password'
\echo '  0) Log out                 17) My listings / cancel'
\set cancel false
\set ctx2 ''
\echo '  (Leave a question empty and press Enter to cancel.)'
\prompt 'Choice: ' c
SELECT :'c' = '0' AS back, :'c' = '1' AS c1, :'c' = '2' AS c2, :'c' = '3' AS c3, :'c' = '4' AS c4,
       :'c' = '5' AS c5, :'c' = '6' AS c6, :'c' = '7' AS c7, :'c' = '8' AS c8, :'c' = '9' AS c9,
       :'c' = '10' AS c10, :'c' = '11' AS c11, :'c' = '12' AS c12, :'c' = '13' AS c13, :'c' = '14' AS c14,
       :'c' = '15' AS c15, :'c' = '16' AS c16, :'c' = '17' AS c17 \gset

\if :c1
    \prompt 'Search word (empty = all): ' q
    SELECT product_id, title, product_type AS type, current_price AS price, discount_pct AS "disc%",
           review_score AS "score%", age_rating AS age, tags
      FROM v_store
     WHERE :'q' = '' OR search_doc @@ plainto_tsquery('simple', :'q')
     ORDER BY review_count DESC LIMIT 20;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'No results, try another word.'
    \else
        \echo 'To add one to your cart, enter its product_id in 4) Add to cart.'
    \endif
\elif :c2
    SELECT product_id, title, product_type AS type, source, playtime_min || 'm' AS "play time",
           achievements_unlocked || '/' || achievements_total AS achievements
      FROM v_library WHERE user_id = :'uid'::bigint ORDER BY acquired_at DESC LIMIT 30;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'Your library is empty. Buy games from the store (1, 4, 6) or redeem a key (7).'
    \endif
\elif :c3
    \set field amount
    \set label 'Amount (max 1000): '
    \ir ask.sql
    \if :cancel
    \else
        SELECT top_up(:'uid'::bigint, :'val'::numeric) AS tx \gset
        \if :ERROR
        \else
            SELECT balance AS bal, cart_total(user_id) AS cart, balance >= cart_total(user_id) AS enough
              FROM v_user WHERE user_id = :'uid'::bigint \gset
            \echo 'Balance topped up. New balance:' :bal 'TL'
            \if :enough
            \else
                \echo 'Note: your cart total is' :cart 'TL, still not enough to buy it.'
            \endif
        \endif
    \endif
\elif :c4
    \set field cart_product
    \set label 'product_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT add_to_cart(:'uid'::bigint, :'val'::bigint) AS done \gset
        \if :ERROR
        \else
            SELECT title AS added FROM product WHERE product_id = :'val'::bigint \gset
            SELECT cart_total(user_id) AS cart, balance AS bal, balance >= cart_total(user_id) AS enough,
                   cart_total(user_id) - balance AS missing
              FROM v_user WHERE user_id = :'uid'::bigint \gset
            \echo :added 'added to cart. Cart total:' :cart 'TL, your balance:' :bal 'TL.'
            \if :enough
                \echo 'Use 6) Checkout to buy.'
            \else
                \echo 'Warning: insufficient balance, top up' :missing 'TL more before buying (3).'
            \endif
        \endif
    \endif
\elif :c5
    SELECT product_id, title, product_type, current_price FROM v_cart WHERE user_id = :'uid'::bigint;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'Your cart is empty.'
    \else
        SELECT cart_total(user_id) AS cart, balance AS bal, balance >= cart_total(user_id) AS enough,
               cart_total(user_id) - balance AS missing
          FROM v_user WHERE user_id = :'uid'::bigint \gset
        \echo 'Cart total:' :cart 'TL, your balance:' :bal 'TL.'
        \if :enough
            \echo 'Your balance is enough, use 6) Checkout to buy.'
        \else
            \echo 'Warning: insufficient balance, top up' :missing 'TL more (3).'
        \endif
        \set field cart_remove
        \set label 'product_id to remove (empty = keep all): '
        \ir ask.sql
        SELECT btrim(:'val') <> '' AS do_remove \gset
        \if :do_remove
            SELECT title AS removed FROM product WHERE product_id = :'val'::bigint \gset
            SELECT remove_from_cart(:'uid'::bigint, :'val'::bigint) AS done \gset
            \if :ERROR
            \else
                SELECT cart_total(:'uid'::bigint) AS cart \gset
                \echo :removed 'removed from cart. New cart total:' :cart 'TL.'
            \endif
        \endif
    \endif
\elif :c6
    SELECT checkout_problem(:'uid'::bigint) AS problem \gset
    \if :{?problem}
        \echo '  ! ' :problem
    \else
        \set field gift
        \set label 'Friend user_id to gift to (empty = for yourself): '
        \ir ask.sql
        SELECT checkout(:'uid'::bigint, nullif(btrim(:'val'), '')::bigint) AS order_id \gset
        \if :ERROR
        \else
            SELECT total AS paid, line_count AS lines FROM v_order_total WHERE order_id = :order_id \gset
            SELECT balance AS bal FROM v_user WHERE user_id = :'uid'::bigint \gset
            SELECT btrim(:'val') <> '' AS was_gift \gset
            \if :was_gift
                SELECT username AS friend FROM app_user WHERE user_id = :'val'::bigint \gset
                \echo 'Gift sent!' :friend 'now owns these products.'
            \else
                \echo 'Purchase complete! The products were added to your library.'
            \endif
            SELECT format('Order no: %s, products: %s, paid: %s TL, remaining balance: %s TL.', :order_id, :lines, :paid, :bal) AS msg \gset
            \echo :msg
        \endif
    \endif
\elif :c7
    \set field key
    \set label 'Key (dashes optional): '
    \ir ask.sql
    \if :cancel
    \else
        SELECT normalize_key(:'val') AS k \gset
        SELECT redeem_key(:'uid'::bigint, :'k') AS lic \gset
        \if :ERROR
        \else
            SELECT p.title AS got FROM license l JOIN product p USING (product_id) WHERE l.license_id = :lic \gset
            \echo 'Key' :k 'redeemed,' :got 'was added to your library.'
        \endif
    \endif
\elif :c8
    \set field play_game
    \set label 'product_id: '
    \ir ask.sql
    \set p :val
    \set ctx2 :val
    \set field open_close
    \set label 'o = open session, c = close session: '
    \ir ask.sql
    \set ctx2 ''
    \if :cancel
    \else
        SELECT lower(:'val') = 'o' AS open_s \gset
        \if :open_s
            SELECT start_session(:'uid'::bigint, :'p'::bigint) AS started \gset
            \if :ERROR
            \else
                \echo 'Session opened, have fun! Close it with c from the same menu when you are done.'
            \endif
        \else
            SELECT ceil(extract(epoch FROM end_session(:'uid'::bigint, :'p'::bigint)) / 60)::int AS mins \gset
            \if :ERROR
            \else
                \echo 'Session closed, you played' :mins 'minutes this session.'
            \endif
        \endif
    \endif
\elif :c9
    \set field review_game
    \set label 'product_id: '
    \ir ask.sql
    \set p :val
    \set field yes_no
    \set label 'Do you recommend it? (y/n): '
    \ir ask.sql
    \set rec :val
    \if :cancel
    \else
        \prompt 'Comment (optional): ' body
        SELECT write_review(:'uid'::bigint, :'p'::bigint, lower(:'rec') = 'y', nullif(btrim(:'body'), '')) AS rid \gset
        \if :ERROR
        \else
            \echo 'Your review was saved, thanks!'
        \endif
    \endif
\elif :c10
    SELECT listing_id, item_name, rarity, game, seller, ask_price FROM v_market ORDER BY listed_at DESC LIMIT 20;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'There are no listings on the market right now.'
    \else
        \echo 'To buy one, enter its listing_id in 11) Buy from market.'
    \endif
\elif :c11
    \set field listing
    \set label 'listing_id: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT buy_listing_lock(:'val'::bigint, :'uid'::bigint) AS tx \gset
        \if :ERROR
        \else
            SELECT balance AS bal FROM v_user WHERE user_id = :'uid'::bigint \gset
            \echo 'Item bought and added to your inventory (12). Remaining balance:' :bal 'TL.'
        \endif
    \endif
\elif :c12
    SELECT item_id, item_name, rarity, game, marketable, listed FROM v_inventory WHERE user_id = :'uid'::bigint ORDER BY item_id;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'Your inventory is empty. Items drop while playing or can be bought on the market (11).'
    \else
        \set field my_item
        \set label 'item_id to sell (empty = cancel): '
        \ir ask.sql
        \set it :val
        SELECT btrim(:'it') <> '' AS do_sell \gset
        \if :do_sell
            \set field item_price
            \set label 'Price: '
            \ir ask.sql
            \if :cancel
            \else
                SELECT list_item(:'uid'::bigint, :'it'::bigint, :'val'::numeric) AS lid \gset
                \if :ERROR
                \else
                    \echo 'Item listed for' :val 'TL, listing no:' :lid
                    \echo 'When it sells the money goes to your wallet (minus the market fee).'
                \endif
            \endif
        \endif
    \endif
\elif :c13
    SELECT order_id, line_no, created_at::date AS date, title, unit_price, order_status, refund_status, refund_check
      FROM v_order_detail WHERE user_id = :'uid'::bigint ORDER BY order_id DESC, line_no LIMIT 15;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'You have no orders yet.'
    \else
        \set field my_order
        \set label 'order_id to refund (empty = cancel): '
        \ir ask.sql
        \set o :val
        SELECT btrim(:'o') <> '' AS do_refund \gset
        \if :do_refund
            \set ctx2 :o
            \set field line
            \set label 'line_no: '
            \ir ask.sql
            \set ctx2 ''
            \if :cancel
            \else
                SELECT request_refund(:'uid'::bigint, :'o'::bigint, :'val'::smallint) AS rid \gset
                \if :ERROR
                \else
                    \echo 'Refund request received, request no:' :rid
                    \echo 'The money returns to your wallet when an admin approves it.'
                \endif
            \endif
        \endif
    \endif
\elif :c14
    SELECT friend_id, (SELECT username FROM app_user WHERE user_id = friend_id) AS friend, since::date
      FROM v_friends WHERE user_id = :'uid'::bigint LIMIT 20;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'You have no friends yet.'
    \endif
    SELECT f.user_id, u.username AS "from", f.since::date AS sent
      FROM friend_of f JOIN app_user u USING (user_id)
     WHERE f.friend_id = :'uid'::bigint AND f.status = 'pending' ORDER BY f.since;
    SELECT :ROW_COUNT > 0 AS has_req \gset
    \if :has_req
        \set field friend_resp
        \set label 'user_id of the request to answer (empty = skip): '
        \ir ask.sql
        \set other :val
        SELECT btrim(:'other') <> '' AS do_answer \gset
        \if :do_answer
            \set field yes_no
            \set label 'Accept? (y/n): '
            \ir ask.sql
            \if :cancel
            \else
                SELECT respond_friend_request(:'uid'::bigint, :'other'::bigint, lower(:'val') = 'y') AS answer \gset
                \if :ERROR
                \else
                    SELECT username AS who FROM app_user WHERE user_id = :'other'::bigint \gset
                    SELECT :'answer' = 'accepted' AS accepted \gset
                    \if :accepted
                        \echo 'You and' :who 'are now friends!'
                    \else
                        \echo 'Request from' :who 'declined.'
                    \endif
                \endif
            \endif
        \endif
    \else
        \echo 'No incoming friend requests.'
    \endif
    \set field friend_req
    \set label 'user_id to send a request to (empty = skip): '
    \ir ask.sql
    SELECT btrim(:'val') <> '' AS do_friend \gset
    \if :do_friend
        SELECT send_friend_request(:'uid'::bigint, :'val'::bigint) AS fstatus \gset
        \if :ERROR
        \else
            SELECT :'fstatus' = 'accepted' AS now_friends \gset
            \if :now_friends
                \echo 'This user had already sent you a request, you are now friends!'
            \else
                \echo 'Friend request sent, you will be friends when they accept.'
            \endif
        \endif
    \endif
\elif :c15
    SELECT product_id, title, common_tags, friends_own, score FROM v_recommendations
     WHERE user_id = :'uid'::bigint ORDER BY rnk;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'No recommendations yet, they will appear as you buy games and add friends.'
    \endif
\elif :c16
    \set hidden
    \set field old_password
    \set label 'Old password: '
    \ir ask.sql
    \unset hidden
    \set old :val
    \unset val
    \if :cancel
    \else
        \ir new_password.sql
    \endif
    \if :cancel
    \else
        SELECT change_password(:'uid'::bigint, :'old', :'pw') AS done \gset
        \if :ERROR
        \else
            \echo 'Password changed, use your new password next time you log in.'
        \endif
    \endif
    \unset old
    \unset pw
\elif :c17
    SELECT listing_id, item_name, rarity, game, ask_price, listed_at::date AS listed
      FROM v_market WHERE seller_id = :'uid'::bigint ORDER BY listed_at DESC;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'You have no active listings. You can list an item with 12) My inventory / sell item.'
    \else
        \set field my_listing
        \set label 'listing_id to cancel (empty = skip): '
        \ir ask.sql
        SELECT btrim(:'val') <> '' AS do_cancel \gset
        \if :do_cancel
            SELECT cancel_listing(:'uid'::bigint, :'val'::bigint) AS done \gset
            \if :ERROR
            \else
                \echo 'Listing' :val 'cancelled, the item is back in your inventory and can be listed again.'
            \endif
        \endif
    \endif
\elif :back
\else
    \echo '  !  Invalid choice, enter a number from 0 to 17.'
\endif

\if :back
    \ir menu.sql
\else
    \if :ERROR
        \ir show_error.sql
    \endif
    \prompt '(press Enter to continue)' dummy
    \ir player.sql
\endif
