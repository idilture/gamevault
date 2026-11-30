SET search_path = gamevault;

CREATE VIEW v_sales_line AS
SELECT ol.order_id, ol.line_no, o.created_at, u.country, p.product_id, p.product_type,
       p.publisher_id, c.name AS publisher, ol.unit_price
  FROM order_line ol
  JOIN orders o ON o.order_id = ol.order_id
  JOIN app_user u ON u.user_id = o.user_id
  JOIN product p ON p.product_id = ol.product_id
  JOIN company c ON c.company_id = p.publisher_id
 WHERE NOT EXISTS (SELECT 1 FROM refund_req r
                    WHERE r.order_id = ol.order_id AND r.line_no = ol.line_no AND r.status = 'approved');

CREATE MATERIALIZED VIEW mv_sales_by_month AS
SELECT date_trunc('month', created_at)::date AS month,
       publisher,
       product_type,
       count(*) AS lines_sold,
       sum(unit_price) AS revenue,
       GROUPING(date_trunc('month', created_at)::date, publisher, product_type) AS grouping_level
  FROM v_sales_line
 GROUP BY ROLLUP (date_trunc('month', created_at)::date, publisher, product_type);

CREATE MATERIALIZED VIEW mv_sales_cube AS
SELECT s.country, t.name AS tag,
       count(*) AS lines_sold,
       sum(s.unit_price) AS revenue,
       GROUPING(s.country, t.name) AS grouping_level
  FROM v_sales_line s
  JOIN tagged tg ON tg.product_id = s.product_id
  JOIN tag t ON t.tag_id = tg.tag_id
 GROUP BY CUBE (s.country, t.name);

CREATE FUNCTION refresh_reports() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = gamevault, pg_temp AS $$
BEGIN
    REFRESH MATERIALIZED VIEW mv_sales_by_month;
    REFRESH MATERIALIZED VIEW mv_sales_cube;
END $$;
