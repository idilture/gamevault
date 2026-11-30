SET search_path = gamevault;

CREATE VIEW v_user AS
SELECT u.user_id, u.username, u.email, u.birth_date, user_age(u.birth_date) AS age,
       u.country, u.joined_at, u.status, w.balance
  FROM app_user u
  LEFT JOIN wallet w ON w.user_id = u.user_id;

CREATE VIEW v_order_total AS
SELECT o.order_id, o.user_id, o.created_at, o.status,
       count(ol.line_no) AS line_count, coalesce(sum(ol.unit_price), 0)::numeric(12,2) AS total
  FROM orders o
  LEFT JOIN order_line ol USING (order_id)
 GROUP BY o.order_id;

CREATE VIEW v_license_playtime AS
SELECT l.license_id, l.user_id, l.product_id, l.status,
       coalesce(floor(sum(extract(epoch FROM (s.ended_at - s.started_at))) / 60), 0)::int AS playtime_min,
       max(s.started_at) AS last_played
  FROM license l
  LEFT JOIN play_session s ON s.license_id = l.license_id AND s.ended_at IS NOT NULL
 GROUP BY l.license_id;

CREATE VIEW v_game_review_score AS
SELECT l.product_id,
       count(*) AS review_count,
       round(100.0 * count(*) FILTER (WHERE r.recommended) / count(*), 1) AS review_score
  FROM review r
  JOIN license l USING (license_id)
 GROUP BY l.product_id;

CREATE VIEW v_bundle_price AS
SELECT b.product_id AS bundle_id, p.title,
       current_price(b.product_id) AS sale_price,
       sum(current_price(bi.product_id))::numeric(12,2) AS bundle_price,
       (sum(current_price(bi.product_id)) - current_price(b.product_id))::numeric(12,2) AS savings,
       count(*) AS item_count
  FROM bundle b
  JOIN product p ON p.product_id = b.product_id
  JOIN bundle_item bi ON bi.bundle_id = b.product_id
 GROUP BY b.product_id, p.title;

CREATE VIEW v_store AS
SELECT p.product_id, p.title, p.product_type, c.name AS publisher, p.release_date, p.age_rating,
       p.base_price,
       d.percent AS discount_pct,
       current_price(p.product_id) AS current_price,
       rs.review_score, coalesce(rs.review_count, 0) AS review_count,
       (SELECT string_agg(t.name, ', ' ORDER BY t.name)
          FROM tagged tg JOIN tag t USING (tag_id) WHERE tg.product_id = p.product_id) AS tags,
       (SELECT string_agg(gp.platform, ', ' ORDER BY gp.platform)
          FROM game_platform gp WHERE gp.product_id = p.product_id) AS platforms,
       p.search_doc
  FROM product p
  JOIN company c ON c.company_id = p.publisher_id
  LEFT JOIN discount d ON d.product_id = p.product_id AND now() >= d.starts_at AND now() < d.ends_at
  LEFT JOIN v_game_review_score rs ON rs.product_id = p.product_id;

CREATE VIEW v_market AS
SELECT l.listing_id, l.item_id, d.name AS item_name, d.rarity, p.title AS game,
       u.username AS seller, l.seller_id, l.ask_price, l.listed_at
  FROM listing l
  JOIN item i ON i.item_id = l.item_id
  JOIN item_def d ON d.product_id = i.product_id AND d.def_no = i.def_no
  JOIN product p ON p.product_id = i.product_id
  JOIN app_user u ON u.user_id = l.seller_id
 WHERE l.status = 'active';

CREATE VIEW v_library AS
SELECT l.user_id, l.license_id, l.product_id, p.title, p.product_type, l.acquired_at,
       CASE WHEN l.key_code IS NOT NULL THEN 'key'
            WHEN ol.gift_to IS NOT NULL THEN 'gift'
            ELSE 'purchase' END AS source,
       pt.playtime_min, pt.last_played,
       (SELECT count(*) FROM unlock un WHERE un.license_id = l.license_id) AS achievements_unlocked,
       (SELECT count(*) FROM achievement a WHERE a.product_id = l.product_id) AS achievements_total
  FROM license l
  JOIN product p ON p.product_id = l.product_id
  JOIN v_license_playtime pt ON pt.license_id = l.license_id
  LEFT JOIN order_line ol ON ol.order_id = l.order_id AND ol.line_no = l.line_no
 WHERE l.status = 'active';

CREATE VIEW v_achievement_rarity AS
SELECT a.product_id, a.ach_no, a.name,
       count(un.license_id) AS unlocked_by,
       o.owners,
       CASE WHEN o.owners = 0 THEN 0
            ELSE round(100.0 * count(un.license_id) / o.owners, 1) END AS unlock_pct
  FROM achievement a
  CROSS JOIN LATERAL (SELECT count(*) AS owners FROM license l
                       WHERE l.product_id = a.product_id AND l.status = 'active') o
  LEFT JOIN unlock un ON un.product_id = a.product_id AND un.ach_no = a.ach_no
                     AND EXISTS (SELECT 1 FROM license l WHERE l.license_id = un.license_id AND l.status = 'active')
 GROUP BY a.product_id, a.ach_no, a.name, o.owners;

CREATE VIEW v_friends AS
SELECT user_id, friend_id, since FROM friend_of WHERE status = 'accepted'
UNION ALL
SELECT friend_id, user_id, since FROM friend_of WHERE status = 'accepted';

CREATE VIEW v_friends_who_own AS
SELECT f.user_id, l.product_id, f.friend_id
  FROM v_friends f
  JOIN license l ON l.user_id = f.friend_id AND l.status = 'active';

CREATE VIEW v_recommendations AS
SELECT user_id, product_id, title, common_tags, friends_own, score, rnk
  FROM (
    SELECT c.user_id, c.product_id, p.title, c.common_tags,
           coalesce(fo.cnt, 0) AS friends_own,
           c.common_tags + coalesce(fo.cnt, 0) AS score,
           row_number() OVER (PARTITION BY c.user_id
                              ORDER BY c.common_tags + coalesce(fo.cnt, 0) DESC, c.product_id) AS rnk
      FROM (SELECT ut.user_id, tg.product_id, count(*) AS common_tags
              FROM (SELECT DISTINCT l.user_id, t.tag_id
                      FROM license l JOIN tagged t USING (product_id)
                     WHERE l.status = 'active') ut
              JOIN tagged tg ON tg.tag_id = ut.tag_id
             WHERE NOT EXISTS (SELECT 1 FROM license l2
                                WHERE l2.user_id = ut.user_id AND l2.product_id = tg.product_id
                                  AND l2.status = 'active')
             GROUP BY ut.user_id, tg.product_id) c
      JOIN product p ON p.product_id = c.product_id
      LEFT JOIN LATERAL (SELECT count(*) AS cnt FROM v_friends_who_own w
                          WHERE w.user_id = c.user_id AND w.product_id = c.product_id) fo ON true
  ) ranked
 WHERE rnk <= 10;

CREATE VIEW v_publisher_due AS
SELECT pub.company_id AS publisher_id, c.name,
       coalesce(s.gross, 0)::numeric(12,2) AS net_sales,
       round(coalesce(s.gross, 0) * (1 - setting('platform_cut_pct') / 100), 2) AS sales_share,
       coalesce(f.fees, 0)::numeric(12,2) AS market_fees,
       coalesce(pd.paid, 0)::numeric(12,2) AS paid,
       (round(coalesce(s.gross, 0) * (1 - setting('platform_cut_pct') / 100), 2)
        + coalesce(f.fees, 0) - coalesce(pd.paid, 0))::numeric(12,2) AS due
  FROM publisher pub
  JOIN company c ON c.company_id = pub.company_id
  LEFT JOIN (SELECT p.publisher_id, sum(ol.unit_price) AS gross
               FROM order_line ol JOIN product p USING (product_id)
              WHERE NOT EXISTS (SELECT 1 FROM refund_req r
                                 WHERE r.order_id = ol.order_id AND r.line_no = ol.line_no
                                   AND r.status = 'approved')
              GROUP BY p.publisher_id) s ON s.publisher_id = pub.company_id
  LEFT JOIN (SELECT p.publisher_id, sum(tx.amount) AS fees
               FROM wallet_tx tx
               JOIN listing l ON l.listing_id = tx.listing_id
               JOIN item i ON i.item_id = l.item_id
               JOIN product p ON p.product_id = i.product_id
              WHERE tx.tx_type = 'market_fee'
              GROUP BY p.publisher_id) f ON f.publisher_id = pub.company_id
  LEFT JOIN (SELECT w.company_id, sum(tx.amount) AS paid
               FROM wallet_tx tx JOIN wallet w USING (wallet_id)
              WHERE tx.tx_type = 'payout' AND w.owner_kind = 'publisher'
              GROUP BY w.company_id) pd ON pd.company_id = pub.company_id;

CREATE VIEW v_wallet AS
SELECT w.wallet_id, w.owner_kind,
       coalesce(u.username, c.name, 'PLATFORM') AS owner_name,
       w.user_id, w.company_id, w.balance
  FROM wallet w
  LEFT JOIN app_user u ON u.user_id = w.user_id
  LEFT JOIN company c ON c.company_id = w.company_id;

CREATE VIEW v_ledger_check AS
SELECT w.wallet_id, w.owner_kind, w.balance, coalesce(t.sum_tx, 0) AS sum_tx
  FROM wallet w
  LEFT JOIN (SELECT wallet_id, sum(amount) AS sum_tx FROM wallet_tx GROUP BY wallet_id) t USING (wallet_id)
 WHERE w.balance <> coalesce(t.sum_tx, 0);

CREATE VIEW v_transfer_check AS
SELECT transfer_id, sum(amount) AS total, string_agg(tx_type, ',' ORDER BY tx_id) AS types
  FROM wallet_tx
 GROUP BY transfer_id
HAVING bool_or(tx_type <> 'topup') AND sum(amount) <> 0;

CREATE VIEW v_cart AS
SELECT c.user_id, c.product_id, p.title, p.product_type, current_price(p.product_id) AS current_price, c.added_at
  FROM cart_item c JOIN product p USING (product_id);

CREATE VIEW v_inventory AS
SELECT i.owner_id AS user_id, i.item_id, d.name AS item_name, d.rarity, p.title AS game,
       d.marketable, i.tradable_after,
       EXISTS (SELECT 1 FROM listing l WHERE l.item_id = i.item_id AND l.status = 'active') AS listed
  FROM item i
  JOIN item_def d ON d.product_id = i.product_id AND d.def_no = i.def_no
  JOIN product p ON p.product_id = i.product_id;

CREATE VIEW v_order_detail AS
SELECT o.order_id, o.user_id, o.created_at, o.status AS order_status, ol.line_no, p.title, ol.unit_price,
       ol.gift_to,
       (SELECT r.status FROM refund_req r WHERE r.order_id = ol.order_id AND r.line_no = ol.line_no
         ORDER BY r.refund_id DESC LIMIT 1) AS refund_status,
       coalesce(refund_problem(ol.order_id, ol.line_no), 'refundable') AS refund_check
  FROM orders o
  JOIN order_line ol ON ol.order_id = o.order_id
  JOIN product p ON p.product_id = ol.product_id;

CREATE VIEW v_refund_queue AS
SELECT r.refund_id, r.requested_at, o.user_id, u.username, r.order_id, r.line_no, p.title, ol.unit_price,
       coalesce(refund_problem(r.order_id, r.line_no, r.requested_at), 'eligible') AS check_result
  FROM refund_req r
  JOIN orders o ON o.order_id = r.order_id
  JOIN app_user u ON u.user_id = o.user_id
  JOIN order_line ol ON ol.order_id = r.order_id AND ol.line_no = r.line_no
  JOIN product p ON p.product_id = ol.product_id
 WHERE r.status = 'pending';
