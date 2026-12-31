-- 1.Filtering & Sorting: Top 5 most expensive available dishes (name, price)
SELECT name, price FROM menu_items
WHERE is_available = True
ORDER BY price DESC, item_id ASC
LIMIT 5;

-- 2.Multi-Table JOIN: The 10 most recent delivered orders showing order_id, customer name, restaurant name, rider name, total_amount, and delivered_at.
SELECT
    o.order_id,
    c.full_name AS customer_name,
    rs.name AS restaurant_name,
    ri.full_name AS rider_name,
    o.total_amount,
    o.delivered_at
FROM orders o
JOIN customers c
    ON o.customer_id = c.customer_id
JOIN restaurants rs
    ON o.restaurant_id = rs.restaurant_id
LEFT JOIN riders ri
    ON o.rider_id = ri.rider_id
WHERE o.status = 'delivered'
ORDER BY o.delivered_at DESC, o.order_id DESC
LIMIT 10;

-- TIE BREAKER WITH ID IN SORTING
-- 3.Aggregation + HAVING: Restaurants with more than 50 non-cancelled orders and their total revenue, sorted highest revenue first.
SELECT
    r.name AS restaurant_name,
    COUNT(*) AS non_cancelled_orders,
    SUM(o.total_amount) AS total_revenue
FROM orders o
JOIN restaurants r
    ON o.restaurant_id = r.restaurant_id
WHERE o.status <> 'cancelled'
GROUP BY r.restaurant_id, r.name
HAVING COUNT(*) > 50
ORDER BY total_revenue DESC;