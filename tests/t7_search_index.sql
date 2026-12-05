\pset pager off
SET search_path = gamevault;

\echo '=========== 1) product (katalog) — index VAR ==========='
SELECT count(*) FROM product WHERE search_doc @@ to_tsquery('simple', 'valley');
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT product_id, title FROM product WHERE search_doc @@ to_tsquery('simple', 'valley');

\echo '--- planlayıcı seq scan''i yasaklanınca (index kullanımı zorlanır) ---'
BEGIN;
SET LOCAL enable_seqscan = off;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT product_id, title FROM product WHERE search_doc @@ to_tsquery('simple', 'valley');
ROLLBACK;

\echo '=========== 1) product — index YOK (DROP, sonra ROLLBACK) ==========='
BEGIN;
DROP INDEX ix_product_search;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT product_id, title FROM product WHERE search_doc @@ to_tsquery('simple', 'valley');
ROLLBACK;

\echo '=========== 2) 100 000 satırlık geçici tablo ==========='
SELECT setseed(0.7);
CREATE TEMP TABLE big_product AS
SELECT g AS product_id,
       (ARRAY['Dark','Lost','Eternal','Hidden','Crimson','Silent','Wild','Ancient','Neon','Frozen',
              'Broken','Golden','Shadow','Cosmic','Iron','Last','Little','Mighty','Secret','Final'])[1 + floor(random() * 20)::int]
       || ' ' ||
       (ARRAY['Kingdom','Odyssey','Frontier','Legends','Empire','Quest','Horizon','Dungeon','Valley','Station',
              'Racer','Tactics','Chronicles','Island','Galaxy','Arena','Forest','Tower','Farm','City'])[1 + floor(random() * 20)::int]
       || ' ' || md5(g::text) AS title
  FROM generate_series(1, 100000) g;
UPDATE big_product SET title = title || ' Starfall' WHERE product_id % 2000 = 0;
ALTER TABLE big_product ADD COLUMN search_doc tsvector GENERATED ALWAYS AS (to_tsvector('simple', title)) STORED;
ANALYZE big_product;

\echo '--- index YOK: sık kelime (valley, ~%5) ve seyrek kelime (starfall, ~50 satır) ---'
SELECT count(*) FROM big_product WHERE search_doc @@ to_tsquery('simple', 'starfall');
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT product_id FROM big_product WHERE search_doc @@ to_tsquery('simple', 'valley');
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT product_id FROM big_product WHERE search_doc @@ to_tsquery('simple', 'starfall');

CREATE INDEX ix_big_product_search ON big_product USING gin (search_doc);
ANALYZE big_product;

\echo '--- GIN index VAR ---'
SELECT count(*) FROM big_product WHERE search_doc @@ to_tsquery('simple', 'starfall');
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT product_id FROM big_product WHERE search_doc @@ to_tsquery('simple', 'valley');
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT product_id FROM big_product WHERE search_doc @@ to_tsquery('simple', 'starfall');

DROP TABLE big_product;
