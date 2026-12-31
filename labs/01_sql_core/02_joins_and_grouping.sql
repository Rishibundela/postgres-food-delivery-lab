-- 1.Anti-join (LEFT JOIN trap!): Find every customer who has zero delivered orders (show customer_id, full_name).
-- Watch out for the classic trap: putting o.status = 'delivered' in WHERE vs. ON gives completely different results! Test both and notice why.
   
SELECT
    c.customer_id,
    c.full_name
FROM customers c
LEFT JOIN orders o
    ON c.customer_id = o.customer_id
    AND o.status = 'delivered'
WHERE o.order_id IS NULL
ORDER BY c.customer_id;

-- 1B. Anti-join using NOT EXISTS
SELECT
    c.customer_id,
    c.full_name
FROM customers c
WHERE NOT EXISTS (
    SELECT 1
    FROM orders o
    WHERE o.customer_id = c.customer_id
      AND o.status = 'delivered'
)
ORDER BY c.customer_id;

-- 2.LATERAL Top-N per group: For each restaurant, show its top 3 most expensive available dishes (restaurant_name, dish_name, price). (Hint: look up LEFT JOIN LATERAL.)
SELECT
    r.name AS restaurant_name,
    mi.name AS dish_name,
    mi.price
FROM restaurants r
LEFT JOIN LATERAL (
    SELECT mi.name, mi.price
    FROM menu_items mi
    WHERE mi.restaurant_id = r.restaurant_id
      AND mi.is_available = TRUE 
    ORDER BY mi.price DESC, mi.item_id ASC
    LIMIT 3
) mi ON TRUE
ORDER BY r.restaurant_id, mi.price DESC;


-- 3.Conditional aggregation (FILTER): In one query over orders, show per restaurant: total orders, delivered count, cancelled count, and cancellation rate (%) rounded to 2 decimals. (Watch out for integer division—3 / 10 is 0 in Postgres!)
SELECT
    r.name AS restaurant_name,
    COUNT(*) AS total_orders,
    COUNT(*) FILTER(
      WHERE o.status = 'delivered'
    ) AS delivered_orders,
    COUNT(*) FILTER(
      WHERE o.status = 'cancelled'
    ) AS cancelled_orders,
    ROUND(
      COUNT(*) FILTER(WHERE o.status = 'cancelled')::NUMERIC / COUNT(*) * 100, 2
    ) AS cancelletion_rate
FROM orders o
JOIN restaurants r
    ON r.restaurant_id = o.restaurant_id
GROUP BY r.restaurant_id, r.name
ORDER BY r.name;

-- 3B. Conditional aggregation including restaurants with zero orders
SELECT
    r.restaurant_id,
    r.name AS restaurant_name,

    COUNT(o.order_id) AS total_orders,

    COUNT(o.order_id) FILTER (
        WHERE o.status = 'delivered'
    ) AS delivered_orders,

    COUNT(o.order_id) FILTER (
        WHERE o.status = 'cancelled'
    ) AS cancelled_orders,

    ROUND(
        COUNT(o.order_id) FILTER (
            WHERE o.status = 'cancelled'
        )::NUMERIC
        / NULLIF(COUNT(o.order_id), 0) * 100,
        2
    ) AS cancellation_rate

FROM restaurants r
LEFT JOIN orders o
    ON r.restaurant_id = o.restaurant_id

GROUP BY r.restaurant_id, r.name
ORDER BY r.name;

-- 4.ROLLUP or GROUPING SETS: In one query, show delivered revenue by (city, cuisine), by city subtotal, and the grand total!
SELECT
    r.city,
    r.cuisine,
    SUM(o.total_amount) AS delivered_revenue
FROM orders o
JOIN restaurants r
    ON r.restaurant_id = o.restaurant_id
WHERE o.status = 'delivered'
GROUP BY ROLLUP (r.city, r.cuisine)
ORDER BY r.city, r.cuisine;

SELECT
    r.city,
    r.cuisine,
    SUM(o.total_amount) AS delivered_revenue
FROM orders o
JOIN restaurants r
    ON r.restaurant_id = o.restaurant_id
WHERE o.status = 'delivered'
GROUP BY GROUPING SETS(
    (r.city, r.cuisine),
    (r.city),
    ()
) 
ORDER BY r.city, r.cuisine;

-- 4B. ROLLUP with GROUPING indicators
SELECT
    r.city,
    r.cuisine,

    GROUPING(r.city) AS city_grouping,
    GROUPING(r.cuisine) AS cuisine_grouping,

    SUM(o.total_amount) AS delivered_revenue

FROM orders o
JOIN restaurants r
    ON r.restaurant_id = o.restaurant_id

WHERE o.status = 'delivered'

GROUP BY ROLLUP (r.city, r.cuisine)

ORDER BY
    r.city NULLS LAST,
    GROUPING(r.cuisine),
    r.cuisine NULLS LAST;