SELECT listing_id AS listing, first_buyer FROM gv_test.t2_ctx WHERE method = 'ssi' \gset
\set buyer :first_buyer + :client_id
BEGIN ISOLATION LEVEL SERIALIZABLE;
SELECT gamevault.try_buy_listing(:listing, :buyer, 'ssi');
COMMIT;
