\set ON_ERROR_STOP on
\set QUIET on
SET search_path = gamevault;
\! mkdir -p data/export

\copy (SELECT user_id, username, birth_date, country, joined_at::date, status FROM app_user ORDER BY user_id) TO 'data/export/users.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM company ORDER BY company_id) TO 'data/export/companies.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT product_id, title, product_type, publisher_id, base_price, release_date, age_rating FROM product ORDER BY product_id) TO 'data/export/products.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM orders ORDER BY order_id) TO 'data/export/orders.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM order_line ORDER BY order_id, line_no) TO 'data/export/order_lines.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT license_id, user_id, product_id, acquired_at, status, order_id, line_no, key_code IS NOT NULL AS from_key FROM license ORDER BY license_id) TO 'data/export/licenses.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM play_session ORDER BY license_id, started_at) TO 'data/export/play_sessions.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM review ORDER BY review_id) TO 'data/export/reviews.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM listing ORDER BY listing_id) TO 'data/export/listings.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM refund_req ORDER BY refund_id) TO 'data/export/refunds.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT tx_id, wallet_id, amount, tx_type, transfer_id, created_at FROM wallet_tx ORDER BY tx_id) TO 'data/export/wallet_tx.csv' WITH (FORMAT csv, HEADER true)

\echo 'Dataset data/export klasörüne yazıldı.'
