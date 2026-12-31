-- Drops only the Food Delivery app tables.
-- Do NOT run DROP SCHEMA public CASCADE, because PostGIS keeps
-- spatial_ref_sys and extension functions inside public.

DROP TABLE IF EXISTS
    rider_location_pings,
    order_status_events,
    reviews,
    promo_redemptions,
    payments,
    order_items,
    orders,
    promo_codes,
    riders,
    menu_items,
    menu_categories,
    restaurants,
    customer_addresses,
    customers
CASCADE;