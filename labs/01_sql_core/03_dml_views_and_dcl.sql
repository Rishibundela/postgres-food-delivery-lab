-- PART A: DML + RETURNING + ON CONFLICT

BEGIN;

--1. Insert a customer and capture its generated ID.
INSERT INTO customers (full_name, email)
VALUES ('Phase 3 Test customer', 'usert@example.com')
RETURNING customer_id, full_name, email;

--2. Retry with uppercase email.
-- The unique index on lowerr(email) detects the duplicate.
INSERT INTO customers (full_name, email)
VALUES ('Phase 3 Test Customer', 'USERT@EXAMPLE.COM')
ON CONFLICT (lower(email)) DO NOTHING
RETURNING customer_id, full_name, email;

--3. Increase the price of one available dish by 10%
-- Return the updated price
UPDATE menu_items
SET price = ROUND(price*1.10, 2)
WHERE item_id = (
  SELECT item_id
  FROM menu_items
  WHERE is_available = TRUE
  ORDER BY item_id LIMIT 1
)
RETURNING item_id, name, price;

-- 4. UNDO ALL CHANGES TO PUBLIC TABLES.
ROLLBACK;

-- PART B: KEYSET PAGINATION

-- First, fetch page 1.
-- Save the delivered_at and order_id from its LAST row.

SELECT
    order_id,
    delivered_at,
    total_amount
FROM orders
WHERE status = 'delivered'
    AND delivered_at IS NOT NULL
ORDER BY delivered_at DESC, order_id DESC
LIMIT 10;

-- Page 2:
-- Replace the example cursor values with the values 
-- from the last row of page 1

SELECT
    order_id,
    delivered_at,
    total_amount
FROM orders
WHERE status = 'delivered'
    AND delivered_at IS NOT NULL
    AND (delivered_at, order_id) < ('2026-12-27 07:26:48.014181+00', 113)
ORDER BY delivered_at DESC, order_id DESC
LIMIT 10;

-- PART C: VIEW

-- Start with a clean isolated shema.
DROP SCHEMA IF EXISTS lab01 CASCADE;

CREATE SCHEMA lab01;

CREATE VIEW lab01.v_active_menu AS
SELECT
    r.restaurant_id,
    r.name AS restaurant_name,
    r.city,
    r.cuisine,
    mi.item_id,
    mi.name AS dish_name,
    mi.price
FROM restaurants r
JOIN menu_items mi
    ON mi.restaurant_id = r.restaurant_id
WHERE r.is_active = TRUE
  AND mi.is_available = TRUE;

-- Verify the view.
SELECT *
FROM lab01.v_active_menu
ORDER BY restaurant_name, price DESC;

-- PART D; DCL - ROLE and permissions

-- Remove an earlier test role if exists.
DROP ROLE IF EXISTS lab_reader;

-- Create a role that cannot login independently.
CREATE ROLE lab_reader NOLOGIN;

-- Allow access to the isolated schema.
GRANT USAGE ON SCHEMA lab01 TO lab_reader;

-- Allow reading the view, but not the underlying public tables.
GRANT SELECT ON lab01.v_active_menu TO lab_reader;

-- Usage on public lets us test table permissions specifically,
GRANT USAGE ON SCHEMA public TO lab_reader;

-- Switch to the lab reader role.
SET ROLE lab_reader;

-- This should work
SELECT *
FROM lab01.v_active_menu
LIMIT 5;

-- This SHOULD FAIL with insufficient_privilege.
-- Catch the expected error so the rest of the script can continue.
DO $$
BEGIN
    BEGIN
        EXECUTE 'SELECT * FROM public.customers';

        RAISE EXCEPTION
            'TEST FAILED: lab_reader unexpectedly accessed public.customers';

    EXCEPTION
        WHEN insufficient_privilege THEN
            RAISE NOTICE
                'TEST PASSED: lab_reader cannot access public.customers';
    END;
END;
$$;


-- Return to the original database role.
RESET ROLE;


-- ============================================================
-- CLEANUP
-- ============================================================

DROP SCHEMA lab01 CASCADE;
REVOKE USAGE ON SCHEMA public FROM lab_reader;
DROP ROLE lab_reader;
