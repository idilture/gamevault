\echo ''
\echo '---------------- Oyuncu menüsü ----------------'
SELECT username || '  |  bakiye: ' || balance || ' TL  |  yaş: ' || age AS "oturum"
  FROM v_user WHERE user_id = :'uid'::bigint;
\echo '  1) Mağazada ara           9) İnceleme yaz'
\echo '  2) Kütüphanem            10) Pazar ilanları'
\echo '  3) Bakiye yükle          11) Pazardan satın al'
\echo '  4) Sepete ekle           12) Envanterim / eşya sat'
\echo '  5) Sepeti göster         13) Siparişlerim / iade iste'
\echo '  6) Satın al (checkout)   14) Arkadaşlık isteği gönder'
\echo '  7) Anahtar kullan        15) Önerilerim'
\echo '  8) Oyna (oturum aç/kapat) 16) Şifre değiştir'
\echo '  0) Çıkış yap'
\prompt 'Seçim: ' c
SELECT :'c' = '0' AS back, :'c' = '1' AS c1, :'c' = '2' AS c2, :'c' = '3' AS c3, :'c' = '4' AS c4,
       :'c' = '5' AS c5, :'c' = '6' AS c6, :'c' = '7' AS c7, :'c' = '8' AS c8, :'c' = '9' AS c9,
       :'c' = '10' AS c10, :'c' = '11' AS c11, :'c' = '12' AS c12, :'c' = '13' AS c13, :'c' = '14' AS c14,
       :'c' = '15' AS c15, :'c' = '16' AS c16 \gset

\if :c1
    \prompt 'Aranacak kelime (boş = tümü): ' q
    SELECT product_id, title, product_type AS type, current_price AS price, discount_pct AS "disc%",
           review_score AS "score%", age_rating AS age, tags
      FROM v_store
     WHERE :'q' = '' OR search_doc @@ plainto_tsquery('simple', :'q')
     ORDER BY review_count DESC LIMIT 20;
\elif :c2
    SELECT product_id, title, product_type AS type, source, playtime_min, achievements_unlocked || '/' || achievements_total AS ach
      FROM v_library WHERE user_id = :'uid'::bigint ORDER BY acquired_at DESC LIMIT 30;
\elif :c3
    \prompt 'Tutar (en fazla 1000): ' amt
    SELECT top_up(:'uid'::bigint, nullif(:'amt', '')::numeric) AS transfer_id;
\elif :c4
    \prompt 'product_id: ' p
    SELECT add_to_cart(:'uid'::bigint, nullif(:'p', '')::bigint);
    SELECT product_id, title, current_price FROM v_cart WHERE user_id = :'uid'::bigint;
\elif :c5
    SELECT product_id, title, product_type, current_price FROM v_cart WHERE user_id = :'uid'::bigint;
    SELECT coalesce(sum(current_price), 0) AS cart_total FROM v_cart WHERE user_id = :'uid'::bigint;
\elif :c6
    \prompt 'Hediye edilecek arkadaşın user_id (kendin için boş bırak): ' g
    SELECT checkout(:'uid'::bigint, nullif(:'g', '')::bigint) AS order_id;
    SELECT * FROM v_order_total WHERE user_id = :'uid'::bigint ORDER BY order_id DESC LIMIT 1;
\elif :c7
    \prompt 'Anahtar (XXXXX-XXXXX-XXXXX): ' k
    SELECT redeem_key(:'uid'::bigint, :'k') AS license_id;
\elif :c8
    \prompt 'product_id: ' p
    \prompt 'a = oturum aç, k = oturumu kapat: ' ak
    SELECT :'ak' = 'a' AS open_s \gset
    \if :open_s
        SELECT start_session(:'uid'::bigint, nullif(:'p', '')::bigint) AS started_at;
    \else
        SELECT end_session(:'uid'::bigint, nullif(:'p', '')::bigint) AS session_length;
    \endif
\elif :c9
    \prompt 'product_id: ' p
    \prompt 'Tavsiye ediyor musun? (e/h): ' rec
    \prompt 'Yorum: ' body
    SELECT write_review(:'uid'::bigint, nullif(:'p', '')::bigint, :'rec' = 'e', :'body') AS review_id;
\elif :c10
    SELECT listing_id, item_name, rarity, game, seller, ask_price FROM v_market ORDER BY listed_at DESC LIMIT 20;
\elif :c11
    \prompt 'listing_id: ' l
    SELECT buy_listing_lock(nullif(:'l', '')::bigint, :'uid'::bigint) AS transfer_id;
\elif :c12
    SELECT item_id, item_name, rarity, game, marketable, listed FROM v_inventory WHERE user_id = :'uid'::bigint ORDER BY item_id;
    \prompt 'Satılacak item_id (vazgeçmek için boş): ' it
    SELECT :'it' <> '' AS do_sell \gset
    \if :do_sell
        \prompt 'Fiyat: ' price
        SELECT list_item(:'uid'::bigint, :'it'::bigint, nullif(:'price', '')::numeric) AS listing_id;
    \endif
\elif :c13
    SELECT order_id, line_no, created_at::date AS date, title, unit_price, order_status, refund_status, refund_check
      FROM v_order_detail WHERE user_id = :'uid'::bigint ORDER BY order_id DESC, line_no LIMIT 15;
    \prompt 'İade istenecek order_id (vazgeçmek için boş): ' o
    SELECT :'o' <> '' AS do_refund \gset
    \if :do_refund
        \prompt 'line_no: ' ln
        SELECT request_refund(:'uid'::bigint, :'o'::bigint, nullif(:'ln', '')::smallint) AS refund_id;
    \endif
\elif :c14
    SELECT friend_id, (SELECT username FROM app_user WHERE user_id = friend_id) AS friend, since::date
      FROM v_friends WHERE user_id = :'uid'::bigint LIMIT 20;
    \prompt 'İstek gönderilecek user_id (boş = vazgeç): ' f
    SELECT :'f' <> '' AS do_friend \gset
    \if :do_friend
        SELECT send_friend_request(:'uid'::bigint, :'f'::bigint) AS status;
    \endif
\elif :c15
    SELECT product_id, title, common_tags, friends_own, score FROM v_recommendations
     WHERE user_id = :'uid'::bigint ORDER BY rnk;
\elif :c16
    \! stty -echo 2>/dev/null
    \prompt 'Eski şifre: ' pw
    \echo ''
    \prompt 'Yeni şifre: ' pw2
    \! stty echo 2>/dev/null
    \echo ''
    SELECT change_password(:'uid'::bigint, :'pw', :'pw2');
    \unset pw
    \unset pw2
\endif

\if :back
    \ir menu.sql
\else
    \prompt '(devam için Enter)' dummy
    \ir player.sql
\endif
