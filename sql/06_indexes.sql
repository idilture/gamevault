SET search_path = gamevault;

CREATE UNIQUE INDEX ux_license_one_active ON license (user_id, product_id) WHERE status = 'active';
CREATE UNIQUE INDEX ux_listing_one_active ON listing (item_id) WHERE status = 'active';
CREATE UNIQUE INDEX ux_refund_one_open ON refund_req (order_id, line_no) WHERE status <> 'rejected';

CREATE INDEX ix_friend_of_friend   ON friend_of (friend_id);
CREATE INDEX ix_product_publisher  ON product (publisher_id);
CREATE INDEX ix_dlc_base_game      ON dlc (base_game_id);
CREATE INDEX ix_bundle_item_prod   ON bundle_item (product_id);
CREATE INDEX ix_develops_product   ON develops (product_id);
CREATE INDEX ix_tagged_tag         ON tagged (tag_id);
CREATE INDEX ix_key_product        ON product_key (product_id);
CREATE INDEX ix_wishlist_product   ON wishlist (product_id);
CREATE INDEX ix_cart_product       ON cart_item (product_id);
CREATE INDEX ix_orders_user        ON orders (user_id);
CREATE INDEX ix_order_line_product ON order_line (product_id);
CREATE INDEX ix_order_line_gift    ON order_line (gift_to) WHERE gift_to IS NOT NULL;
CREATE INDEX ix_license_user       ON license (user_id);
CREATE INDEX ix_license_product    ON license (product_id);
CREATE INDEX ix_license_line       ON license (order_id, line_no);
CREATE INDEX ix_refund_admin       ON refund_req (admin_id);
CREATE INDEX ix_unlock_ach         ON unlock (product_id, ach_no);
CREATE INDEX ix_item_owner         ON item (owner_id);
CREATE INDEX ix_item_def           ON item (product_id, def_no);
CREATE INDEX ix_listing_item       ON listing (item_id);
CREATE INDEX ix_listing_seller     ON listing (seller_id);
CREATE INDEX ix_listing_buyer      ON listing (buyer_id);
CREATE INDEX ix_wallet_tx_order    ON wallet_tx (order_id)   WHERE order_id IS NOT NULL;
CREATE INDEX ix_wallet_tx_refund   ON wallet_tx (refund_id)  WHERE refund_id IS NOT NULL;
CREATE INDEX ix_wallet_tx_listing  ON wallet_tx (listing_id) WHERE listing_id IS NOT NULL;
CREATE INDEX ix_wallet_tx_transfer ON wallet_tx (transfer_id);
CREATE INDEX ix_market_attempt_l   ON market_attempt (listing_id);

CREATE INDEX ix_product_search     ON product USING gin (search_doc);
CREATE INDEX ix_orders_created     ON orders (created_at);
CREATE INDEX ix_wallet_tx_wallet   ON wallet_tx (wallet_id, created_at);
CREATE INDEX ix_listing_status     ON listing (status, listed_at);
