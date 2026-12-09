# Design changes

This file lists every deliberate difference between the implementation and the proposal (`230303020_TURE.pdf`) and EER diagram (`230303020_TURE_EER.pdf`). The final EER diagram and report should be updated with section A; sections B and C are explained in the report text.

## A. Changes to show in the EER diagram

1. **GRANTS is ORDER_LINE 1 – N LICENSE, not 1 – 1.** A bundle line gives one license for every product in the bundle. If the user already owns part of the bundle, only the missing products are licensed; if they own all of it, the bundle is rejected (GV004).
2. **WALLET_TX has a new attribute `transfer_id`.** It groups the ledger rows of one operation (checkout, market sale, refund, payout) and comes from `transfer_seq`. Every group except a top-up sums to zero; a deferred constraint trigger checks this at commit (GV015).
3. **One active license per product, not one license per product.** The proposal had `unique (user_id, product_id)`. The implementation uses `UNIQUE (user_id, product_id) WHERE status = 'active'` (a partial unique index). A refunded license becomes `revoked` and stays as history, and the product can be bought again.
4. **Only one platform wallet.** A partial unique index allows a single WALLET row with `owner_kind = 'platform'`. Add this as a note on WALLET.
5. **FRIEND_OF is directed and has one row per pair.** `user_id` is the user who sent the request (or blocked). A unique index on `(least(user_id, friend_id), greatest(user_id, friend_id))` allows one row per pair. `status` is `pending`, `accepted` or `blocked`.
6. **New attributes for login:** `password_hash` on USER, PUBLISHER and ADMIN, and `email` on ADMIN (admins log in with email). Passwords are stored as bcrypt hashes (`pgcrypto`).
7. **REVIEW.playtime_min is stored, not derived.** A trigger copies the license's playtime at the moment the review is written. It is a historical value, like `unit_price` in ORDER_LINE.
8. **PRODUCT has a stored generated column `search_doc`** (`tsvector` of the title) with a GIN index, used by the store search and test T7.

## B. Technical tables that are not in the EER

9. **`settings`**: business constants in one place: `platform_cut_pct = 30`, `refund_max_days = 14`, `refund_max_playtime_min = 120`, `market_min_price = 0.03`, `topup_max = 1000`.
10. **`market_attempt`**: a log of purchase attempts (method, result code, time), used to measure T2.
11. **`gv_test` schema**: created only by the T1–T3 test scripts to pass listing and buyer ids between sessions.

## C. Mapping and implementation decisions

12. **Table names:** `USER → app_user` and `ORDER → orders` (reserved words); `IN_CART → cart_item`, `WISHES → wishlist`, `INCLUDES → bundle_item`, `UNLOCKS → unlock`, `platforms → game_platform`.
13. **Functions instead of procedures.** The proposal said every use case is a stored procedure. Following the course's guidance, every use case is a user-defined function (UDF) in PL/pgSQL, called from psql. The API functions are `SECURITY DEFINER`; the roles can only call them and read views.
14. **Disjoint specialization is declarative.** Each subclass table (`game`, `dlc`, `bundle`) has a `product_type` column fixed by a CHECK and a composite foreign key `(product_id, product_type) → product`. A product therefore cannot be in two subclass tables. The **total** rule (every product has a subclass row) is a `DEFERRABLE INITIALLY DEFERRED` constraint trigger checked at commit (GV016).
15. **No bundle inside a bundle, by foreign key.** `bundle_item.item_type` is limited to `game` or `dlc` and is part of a composite foreign key to `product`. "A bundle has at least 2 products" is a deferred constraint trigger.
16. **Market minimum price.** A CHECK cannot read another table, so `listing.ask_price` only has `CHECK (ask_price > 0)`; the 0.03 TL minimum from `settings` is enforced by `list_item` (GV011).
17. **Keys only for games and DLCs.** `license.key_code` is UNIQUE and one key gives one license, so bundles have no keys (GV019).
18. **Refund timing.** The 14-day limit is measured at the time of the request (`requested_at`), so a late admin decision does not cancel a valid request. Playtime is measured again at approval, so playing after the request still blocks the refund.
19. **Tags belong to games only** (`tagged.product_id → game`). The CUBE report `mv_sales_cube` therefore covers game sales, and a game with several tags is counted under each tag.
20. **Publisher share.** Checkout moves the full price to the platform wallet. `v_publisher_due` gives each publisher 70% of its net sales (refunded lines excluded) plus the market fees of its games, minus what was already paid. If a refund comes after a payout, the amount due can go below zero; `pay_publisher` then returns GV009 and the difference is settled by later sales.
21. **Five derived attributes are views:** age (`v_user`), review score (`v_game_review_score`), bundle price (`v_bundle_price`), order total (`v_order_total`) and playtime (`v_license_playtime`).
22. **Read helpers run as their owner.** `current_price`, `refund_problem` and `setting` are `SECURITY DEFINER`, because the views that the roles may read call them. Without this a player could not read `v_store`.
23. **Extra error codes** beyond the proposal: GV015 (ledger), GV016 (specialization), GV017 (play session), GV018 (friendship), GV019 (invalid value), GV020 (SSI function outside SERIALIZABLE), GV021 (review already written), GV022 (wrong login).
24. **Extra views for the menu:** `v_cart`, `v_inventory`, `v_order_detail`, `v_refund_queue`, `v_market`, `v_wallet`, `v_sales_line`, `v_friends`, `v_recommendations`.
25. **Generated dates.** So that reports cover several months, the generator moves `orders.created_at`, `license.acquired_at` and play sessions into the past at the end. `wallet_tx` is append-only, so ledger rows keep their real insert time.
26. **Catalog size.** The proposal planned about 300 products. 81 are written by hand in `data/catalog/`; 219 more (179 games and 40 DLCs) are generated through the publisher API in `sql/51_generate.sql`.
27. **Final size:** 34 tables (the proposal estimated about 30), including `settings` and `market_attempt`.
