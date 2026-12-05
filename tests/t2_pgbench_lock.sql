SELECT listing_id AS listing, first_buyer FROM gv_test.t2_ctx WHERE method = 'lock' \gset
\set buyer :first_buyer + :client_id
SELECT gamevault.try_buy_listing(:listing, :buyer, 'lock');
