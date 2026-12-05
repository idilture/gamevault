\echo ''
\echo '---------------- Yayıncı menüsü ----------------'
SELECT name || '  |  alacak: ' || due || ' TL' AS "oturum" FROM v_publisher_due WHERE publisher_id = :'pid'::bigint;
\echo '  1) Ürünlerim              5) Anahtar üret'
\echo '  2) Oyun yayınla           6) Alacak durumu'
\echo '  3) İndirim oluştur        7) Aylık satış raporu (ROLLUP)'
\echo '  4) Fiyat güncelle         0) Ana menüye dön'
\prompt 'Seçim: ' c
SELECT :'c' = '0' AS back, :'c' = '1' AS c1, :'c' = '2' AS c2, :'c' = '3' AS c3, :'c' = '4' AS c4,
       :'c' = '5' AS c5, :'c' = '6' AS c6, :'c' = '7' AS c7 \gset

\if :c1
    SELECT s.product_id, s.title, s.product_type AS type, s.base_price, s.current_price, s.discount_pct AS "disc%",
           s.review_score AS "score%", s.review_count
      FROM v_store s JOIN product p USING (product_id)
     WHERE p.publisher_id = :'pid'::bigint ORDER BY s.product_id;
\elif :c2
    \prompt 'Başlık: ' t
    \prompt 'Fiyat: ' pr
    \prompt 'Yaş sınırı (0,3,7,12,16,18): ' age
    SELECT publish_product(:'pid'::bigint, :'t', 'game', nullif(:'pr', '')::numeric, current_date,
                           nullif(:'age', '')::smallint) AS product_id;
\elif :c3
    \prompt 'product_id: ' p
    \prompt 'İndirim yüzdesi: ' pct
    \prompt 'Kaç gün sürecek: ' days
    SELECT create_discount(:'pid'::bigint, nullif(:'p', '')::bigint, nullif(:'pct', '')::numeric,
                           now(), now() + nullif(:'days', '')::int * interval '1 day') AS discount_id;
\elif :c4
    \prompt 'product_id: ' p
    \prompt 'Yeni fiyat: ' pr
    SELECT update_price(:'pid'::bigint, nullif(:'p', '')::bigint, nullif(:'pr', '')::numeric);
    SELECT product_id, title, base_price, current_price FROM v_store WHERE product_id = nullif(:'p', '')::bigint;
\elif :c5
    \prompt 'product_id: ' p
    \prompt 'Adet: ' n
    SELECT generate_keys(:'pid'::bigint, nullif(:'p', '')::bigint, nullif(:'n', '')::int) AS key_code;
\elif :c6
    SELECT * FROM v_publisher_due WHERE publisher_id = :'pid'::bigint;
\elif :c7
    SELECT month, product_type, lines_sold, revenue
      FROM mv_sales_by_month
     WHERE publisher = (SELECT name FROM company WHERE company_id = :'pid'::bigint)
     ORDER BY month DESC NULLS FIRST, product_type NULLS FIRST LIMIT 30;
\endif

\if :back
    \ir menu.sql
\else
    \prompt '(devam için Enter)' dummy
    \ir publisher.sql
\endif
