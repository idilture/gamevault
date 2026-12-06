\echo ''
\echo '---------------- Publisher menu ----------------'
SELECT name || '  |  due: ' || due || ' TL' AS "session" FROM v_publisher_due WHERE publisher_id = :'pid'::bigint;
\echo '  1) My products            5) Generate keys'
\echo '  2) Publish a game         6) Amount due'
\echo '  3) Create a discount      7) Monthly sales report (ROLLUP)'
\echo '  4) Update price           0) Log out'
\set cancel false
\set ctx2 ''
\echo '  (Leave a question empty and press Enter to cancel.)'
\prompt 'Choice: ' c
SELECT :'c' = '0' AS back, :'c' = '1' AS c1, :'c' = '2' AS c2, :'c' = '3' AS c3, :'c' = '4' AS c4,
       :'c' = '5' AS c5, :'c' = '6' AS c6, :'c' = '7' AS c7 \gset

\if :c1
    SELECT s.product_id, s.title, s.product_type AS type, s.base_price, s.current_price, s.discount_pct AS "disc%",
           s.review_score AS "score%", s.review_count
      FROM v_store s JOIN product p USING (product_id)
     WHERE p.publisher_id = :'pid'::bigint ORDER BY s.product_id;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'You have no products yet, add one with 2) Publish a game.'
    \endif
\elif :c2
    \set field title
    \set label 'Title: '
    \ir ask.sql
    \set t :val
    \set field price
    \set label 'Price: '
    \ir ask.sql
    \set pr :val
    \set field age
    \set label 'Age rating (0,3,7,12,16,18): '
    \ir ask.sql
    \if :cancel
    \else
        SELECT publish_product(:'pid'::bigint, btrim(:'t'), 'game', :'pr'::numeric, current_date, :'val'::smallint) AS new_id \gset
        \if :ERROR
        \else
            \echo :t 'published, product id:' :new_id
            \echo 'It shows up in the store right away; use this id for discounts (3) and keys (5).'
        \endif
    \endif
\elif :c3
    \set field discount_product
    \set label 'product_id: '
    \ir ask.sql
    \set p :val
    \set field percent
    \set label 'Discount percent: '
    \ir ask.sql
    \set pct :val
    \set field days
    \set label 'Duration in days: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT create_discount(:'pid'::bigint, :'p'::bigint, :'pct'::numeric,
                               now(), now() + :'val'::int * interval '1 day') AS did \gset
        \if :ERROR
        \else
            SELECT title AS ptitle, current_price(product_id) AS newp, to_char(now() + :'val'::int * interval '1 day', 'DD.MM.YYYY') AS until
              FROM product WHERE product_id = :'p'::bigint \gset
            SELECT format('%s is now %s%% off, new price %s TL, ends: %s', :'ptitle', :'pct', :newp, :'until') AS msg \gset
            \echo :msg
        \endif
    \endif
\elif :c4
    \set field pub_product
    \set label 'product_id: '
    \ir ask.sql
    \set p :val
    \set field price
    \set label 'New price: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT update_price(:'pid'::bigint, :'p'::bigint, :'val'::numeric) AS done \gset
        \if :ERROR
        \else
            SELECT title AS ptitle, current_price(product_id) AS newp, current_price(product_id) < base_price AS discounted
              FROM product WHERE product_id = :'p'::bigint \gset
            \echo :ptitle 'now costs' :val 'TL.'
            \if :discounted
                \echo 'Because a discount is active, the store shows' :newp 'TL for now.'
            \endif
        \endif
    \endif
\elif :c5
    \set field key_product
    \set label 'product_id: '
    \ir ask.sql
    \set p :val
    \set field count
    \set label 'Count (1-100): '
    \ir ask.sql
    \if :cancel
    \else
        SELECT generate_keys(:'pid'::bigint, :'p'::bigint, :'val'::int) AS key_code;
        \if :ERROR
        \else
            \echo :val 'keys generated. Players can enter them with 7) Redeem key.'
        \endif
    \endif
\elif :c6
    SELECT name, net_sales, sales_share, market_fees, paid, due FROM v_publisher_due WHERE publisher_id = :'pid'::bigint;
    SELECT due > 0 AS has_due FROM v_publisher_due WHERE publisher_id = :'pid'::bigint \gset
    \if :has_due
        \echo 'The amount due goes to your wallet when an admin pays it out.'
    \else
        \echo 'Nothing is due to you right now.'
    \endif
\elif :c7
    SELECT month, product_type, lines_sold, revenue
      FROM mv_sales_by_month
     WHERE publisher = (SELECT name FROM company WHERE company_id = :'pid'::bigint)
     ORDER BY month DESC NULLS FIRST, product_type NULLS FIRST LIMIT 30;
    SELECT :ROW_COUNT = 0 AS empty \gset
    \if :empty
        \echo 'No sales in the report. New sales appear after an admin refreshes the reports.'
    \else
        \echo 'Rows with an empty month/type are ROLLUP subtotals.'
    \endif
\elif :back
\else
    \echo '  !  Invalid choice, enter a number from 0 to 7.'
\endif

\if :back
    \ir menu.sql
\else
    \if :ERROR
        \ir show_error.sql
    \endif
    \prompt '(press Enter to continue)' dummy
    \ir publisher.sql
\endif
