\echo ''
\echo '---------------- Yayıncı menüsü ----------------'
SELECT name || '  |  alacak: ' || due || ' TL' AS "oturum" FROM v_publisher_due WHERE publisher_id = :'pid'::bigint;
\echo '  1) Ürünlerim              5) Anahtar üret'
\echo '  2) Oyun yayınla           6) Alacak durumu'
\echo '  3) İndirim oluştur        7) Aylık satış raporu (ROLLUP)'
\echo '  4) Fiyat güncelle         0) Çıkış yap'
\set cancel false
\echo '  (Bir soruyu boş bırakıp Enter''a basarsan işlemden vazgeçersin.)'
\prompt 'Seçim: ' c
SELECT :'c' = '0' AS back, :'c' = '1' AS c1, :'c' = '2' AS c2, :'c' = '3' AS c3, :'c' = '4' AS c4,
       :'c' = '5' AS c5, :'c' = '6' AS c6, :'c' = '7' AS c7 \gset

\if :c1
    SELECT s.product_id, s.title, s.product_type AS type, s.base_price, s.current_price, s.discount_pct AS "disc%",
           s.review_score AS "score%", s.review_count
      FROM v_store s JOIN product p USING (product_id)
     WHERE p.publisher_id = :'pid'::bigint ORDER BY s.product_id;
\elif :c2
    \set field title
    \set label 'Başlık: '
    \ir ask.sql
    \set t :val
    \set field price
    \set label 'Fiyat: '
    \ir ask.sql
    \set pr :val
    \set field age
    \set label 'Yaş sınırı (0,3,7,12,16,18): '
    \ir ask.sql
    \if :cancel
    \else
        SELECT publish_product(:'pid'::bigint, btrim(:'t'), 'game', :'pr'::numeric, current_date, :'val'::smallint) AS product_id;
    \endif
\elif :c3
    \set field pub_product
    \set label 'product_id: '
    \ir ask.sql
    \set p :val
    \set field percent
    \set label 'İndirim yüzdesi: '
    \ir ask.sql
    \set pct :val
    \set field days
    \set label 'Kaç gün sürecek: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT create_discount(:'pid'::bigint, :'p'::bigint, :'pct'::numeric,
                               now(), now() + :'val'::int * interval '1 day') AS discount_id;
    \endif
\elif :c4
    \set field pub_product
    \set label 'product_id: '
    \ir ask.sql
    \set p :val
    \set field price
    \set label 'Yeni fiyat: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT update_price(:'pid'::bigint, :'p'::bigint, :'val'::numeric);
        \if :ERROR
        \else
            SELECT product_id, title, base_price, current_price FROM v_store WHERE product_id = :'p'::bigint;
        \endif
    \endif
\elif :c5
    \set field pub_product
    \set label 'product_id: '
    \ir ask.sql
    \set p :val
    \set field count
    \set label 'Adet: '
    \ir ask.sql
    \if :cancel
    \else
        SELECT generate_keys(:'pid'::bigint, :'p'::bigint, :'val'::int) AS key_code;
    \endif
\elif :c6
    SELECT * FROM v_publisher_due WHERE publisher_id = :'pid'::bigint;
\elif :c7
    SELECT month, product_type, lines_sold, revenue
      FROM mv_sales_by_month
     WHERE publisher = (SELECT name FROM company WHERE company_id = :'pid'::bigint)
     ORDER BY month DESC NULLS FIRST, product_type NULLS FIRST LIMIT 30;
\elif :back
\else
    \echo '  !  Geçersiz seçim, 0 ile 7 arasında bir sayı yaz.'
\endif

\if :back
    \ir menu.sql
\else
    \if :ERROR
        \ir show_error.sql
    \endif
    \prompt '(devam için Enter)' dummy
    \ir publisher.sql
\endif
