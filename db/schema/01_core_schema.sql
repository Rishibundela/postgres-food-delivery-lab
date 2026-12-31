-- ============================================================
-- Food Delivery Platform
-- Core Schema | PostgreSQL 17+
-- File: db/schema/01_core_schema.sql
--
-- Design goals:
-- 1. Enforce business rules at the database level.
-- 2. Preserve historical order and payment information.
-- 3. Prevent cross-restaurant / mismatched-ownership links.
-- 4. Keep performance indexes separate for later experiments.
-- ============================================================


-- ============================================================
-- 1. CUSTOMERS
-- ============================================================

CREATE TABLE IF NOT EXISTS customers (
    customer_id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name               TEXT NOT NULL
                            CHECK (length(trim(full_name)) > 0),
    email                   TEXT NOT NULL
                            CHECK (length(trim(email)) > 0),
    phone                   TEXT,
    referred_by_customer_id BIGINT
                            REFERENCES customers(customer_id)
                            ON DELETE SET NULL,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Case-insensitive email uniqueness without requiring citext.
CREATE UNIQUE INDEX IF NOT EXISTS uq_customers_email_lower
    ON customers (lower(email));


-- ============================================================
-- 2. CUSTOMER ADDRESSES
-- ============================================================

CREATE TABLE IF NOT EXISTS customer_addresses (
    address_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id BIGINT NOT NULL
                REFERENCES customers(customer_id)
                ON DELETE CASCADE,
    label       TEXT NOT NULL
                CHECK (length(trim(label)) > 0),
    street      TEXT NOT NULL
                CHECK (length(trim(street)) > 0),
    city        TEXT NOT NULL
                CHECK (length(trim(city)) > 0),
    postal_code TEXT NOT NULL
                CHECK (length(trim(postal_code)) > 0),
    lat         DOUBLE PRECISION NOT NULL
                CHECK (lat BETWEEN -90 AND 90),
    lon         DOUBLE PRECISION NOT NULL
                CHECK (lon BETWEEN -180 AND 180),
    is_default  BOOLEAN NOT NULL DEFAULT false,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- At most one default address per customer.
CREATE UNIQUE INDEX IF NOT EXISTS uq_customer_addresses_one_default
    ON customer_addresses (customer_id)
    WHERE is_default;


-- ============================================================
-- 3. RESTAURANTS
-- ============================================================

CREATE TABLE IF NOT EXISTS restaurants (
    restaurant_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name             TEXT NOT NULL
                     CHECK (length(trim(name)) > 0),
    slug             TEXT NOT NULL UNIQUE
                     CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
    cuisine          TEXT NOT NULL
                     CHECK (length(trim(cuisine)) > 0),
    city             TEXT NOT NULL
                     CHECK (length(trim(city)) > 0),
    lat              DOUBLE PRECISION NOT NULL
                     CHECK (lat BETWEEN -90 AND 90),
    lon              DOUBLE PRECISION NOT NULL
                     CHECK (lon BETWEEN -180 AND 180),
    is_active        BOOLEAN NOT NULL DEFAULT true,
    avg_prep_minutes INT NOT NULL DEFAULT 20
                     CHECK (avg_prep_minutes > 0),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);


-- ============================================================
-- 4. MENU CATEGORIES
-- ============================================================

CREATE TABLE IF NOT EXISTS menu_categories (
    category_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    restaurant_id      BIGINT NOT NULL
                       REFERENCES restaurants(restaurant_id)
                       ON DELETE CASCADE,
    parent_category_id BIGINT,
    name               TEXT NOT NULL
                       CHECK (length(trim(name)) > 0),
    sort_order         INT NOT NULL DEFAULT 0
                       CHECK (sort_order >= 0),

    CHECK (
        parent_category_id IS NULL
        OR parent_category_id <> category_id
    ),

    -- Required as the target key for composite foreign keys.
    UNIQUE (category_id, restaurant_id),

    -- A category's parent must belong to the same restaurant.
    -- Column-specific SET NULL is valid on ON DELETE in PostgreSQL 15+.
    CONSTRAINT fk_category_parent_same_restaurant
        FOREIGN KEY (parent_category_id, restaurant_id)
        REFERENCES menu_categories (category_id, restaurant_id)
        ON DELETE SET NULL (parent_category_id)
);


-- ============================================================
-- 5. MENU ITEMS
-- ============================================================

CREATE TABLE IF NOT EXISTS menu_items (
    item_id       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    restaurant_id BIGINT NOT NULL
                  REFERENCES restaurants(restaurant_id)
                  ON DELETE CASCADE,
    category_id   BIGINT,
    name          TEXT NOT NULL
                  CHECK (length(trim(name)) > 0),
    description   TEXT,
    price         NUMERIC(10, 2) NOT NULL
                  CHECK (price >= 0),
    is_available  BOOLEAN NOT NULL DEFAULT true,
    modifiers     JSONB NOT NULL DEFAULT '{}'::jsonb
                  CHECK (jsonb_typeof(modifiers) = 'object'),
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Required as the target key for order_items.
    UNIQUE (item_id, restaurant_id),

    -- Prevents an item from referencing another restaurant's category.
    CONSTRAINT fk_menu_item_category_same_restaurant
        FOREIGN KEY (category_id, restaurant_id)
        REFERENCES menu_categories (category_id, restaurant_id)
        ON DELETE SET NULL (category_id)
);


-- ============================================================
-- 6. RIDERS
-- ============================================================

CREATE TABLE IF NOT EXISTS riders (
    rider_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name    TEXT NOT NULL
                 CHECK (length(trim(full_name)) > 0),
    phone        TEXT NOT NULL UNIQUE
                 CHECK (length(trim(phone)) > 0),
    vehicle_type TEXT NOT NULL
                 CHECK (vehicle_type IN (
                     'bicycle', 'scooter', 'motorcycle', 'car'
                 )),
    status       TEXT NOT NULL DEFAULT 'offline'
                 CHECK (status IN ('offline', 'available', 'busy')),
    current_lat  DOUBLE PRECISION
                 CHECK (current_lat BETWEEN -90 AND 90),
    current_lon  DOUBLE PRECISION
                 CHECK (current_lon BETWEEN -180 AND 180),
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Both coordinates must be present or both must be NULL.
    CHECK ((current_lat IS NULL) = (current_lon IS NULL))
);


-- ============================================================
-- 7. PROMO CODES
-- ============================================================

CREATE TABLE IF NOT EXISTS promo_codes (
    promo_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code             TEXT NOT NULL UNIQUE
                     CHECK (
                         length(trim(code)) > 0
                         AND code = upper(trim(code))
                     ),
    discount_type    TEXT NOT NULL
                     CHECK (discount_type IN ('percent', 'flat')),
    discount_value   NUMERIC(10, 2) NOT NULL
                     CHECK (discount_value > 0),
    min_order_amount NUMERIC(10, 2) NOT NULL DEFAULT 0
                     CHECK (min_order_amount >= 0),
    max_redemptions  INT
                     CHECK (
                         max_redemptions IS NULL
                         OR max_redemptions > 0
                     ),
    valid_window     TSTZRANGE NOT NULL
                     CHECK (NOT isempty(valid_window)),
    is_active        BOOLEAN NOT NULL DEFAULT true,

    -- Percentage discounts cannot exceed 100%.
    CHECK (
        discount_type <> 'percent'
        OR discount_value <= 100
    )
);


-- ============================================================
-- 8. ORDERS
-- ============================================================

CREATE TABLE IF NOT EXISTS orders (
    order_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id      BIGINT NOT NULL
                     REFERENCES customers(customer_id)
                     ON DELETE RESTRICT,
    restaurant_id    BIGINT NOT NULL
                     REFERENCES restaurants(restaurant_id)
                     ON DELETE RESTRICT,
    -- RESTRICT preserves historical orders & reviewed rider integrity
    -- (deactivate riders in production instead of hard-deleting them).
    rider_id         BIGINT
                     REFERENCES riders(rider_id)
                     ON DELETE RESTRICT,

    status           TEXT NOT NULL DEFAULT 'placed'
                     CHECK (status IN (
                         'placed',
                         'accepted',
                         'preparing',
                         'ready_for_pickup',
                         'picked_up',
                         'delivered',
                         'cancelled'
                     )),

    subtotal         NUMERIC(10, 2) NOT NULL
                     CHECK (subtotal >= 0),
    delivery_fee     NUMERIC(10, 2) NOT NULL DEFAULT 0
                     CHECK (delivery_fee >= 0),
    discount_amount  NUMERIC(10, 2) NOT NULL DEFAULT 0
                     CHECK (discount_amount >= 0),
    tip_amount       NUMERIC(10, 2) NOT NULL DEFAULT 0
                     CHECK (tip_amount >= 0),
    total_amount     NUMERIC(10, 2) NOT NULL
                     CHECK (total_amount >= 0),

    delivery_address JSONB NOT NULL
                     CHECK (jsonb_typeof(delivery_address) = 'object'),

    idempotency_key  TEXT UNIQUE,

    placed_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    accepted_at      TIMESTAMPTZ,
    picked_up_at     TIMESTAMPTZ,
    delivered_at     TIMESTAMPTZ,
    cancelled_at     TIMESTAMPTZ,

    -- Required composite keys for related-table integrity.
    UNIQUE (order_id, restaurant_id),
    UNIQUE (order_id, customer_id),
    UNIQUE (order_id, customer_id, restaurant_id),
    UNIQUE (order_id, rider_id),

    CHECK (
        total_amount =
        subtotal + delivery_fee - discount_amount + tip_amount
    ),

    -- Prevents a discount from reducing the rider's tip.
    CHECK (discount_amount <= subtotal + delivery_fee),

    CHECK (accepted_at IS NULL OR accepted_at >= placed_at),

    CHECK (
        picked_up_at IS NULL
        OR picked_up_at >= COALESCE(accepted_at, placed_at)
    ),

    CHECK (
        delivered_at IS NULL
        OR delivered_at >= COALESCE(picked_up_at, accepted_at, placed_at)
    ),

    CHECK (cancelled_at IS NULL OR cancelled_at >= placed_at)
);


-- ============================================================
-- 9. ORDER ITEMS
-- ============================================================

CREATE TABLE IF NOT EXISTS order_items (
    order_item_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    order_id           BIGINT NOT NULL,
    restaurant_id      BIGINT NOT NULL,
    item_id            BIGINT NOT NULL,

    quantity           INT NOT NULL
                       CHECK (quantity > 0),
    unit_price         NUMERIC(10, 2) NOT NULL
                       CHECK (unit_price >= 0),
    selected_modifiers JSONB NOT NULL DEFAULT '{}'::jsonb
                       CHECK (jsonb_typeof(selected_modifiers) = 'object'),

    -- Order must belong to this restaurant.
    CONSTRAINT fk_order_item_order_restaurant
        FOREIGN KEY (order_id, restaurant_id)
        REFERENCES orders (order_id, restaurant_id)
        ON DELETE CASCADE,

    -- Menu item must belong to the same restaurant.
    CONSTRAINT fk_order_item_menu_restaurant
        FOREIGN KEY (item_id, restaurant_id)
        REFERENCES menu_items (item_id, restaurant_id)
        ON DELETE RESTRICT
);


-- ============================================================
-- 10. PAYMENTS
-- ============================================================

CREATE TABLE IF NOT EXISTS payments (
    payment_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id        BIGINT NOT NULL
                    REFERENCES orders(order_id)
                    ON DELETE RESTRICT,
    method          TEXT NOT NULL
                    CHECK (method IN ('card', 'upi', 'wallet', 'cash')),
    status          TEXT NOT NULL DEFAULT 'pending'
                    CHECK (status IN (
                        'pending', 'succeeded', 'failed', 'refunded'
                    )),
    amount          NUMERIC(10, 2) NOT NULL
                    CHECK (amount > 0),
    external_ref    TEXT UNIQUE,
    idempotency_key TEXT UNIQUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    settled_at      TIMESTAMPTZ,

    CHECK (settled_at IS NULL OR settled_at >= created_at)
);


-- ============================================================
-- 11. PROMO REDEMPTIONS
-- ============================================================

CREATE TABLE IF NOT EXISTS promo_redemptions (
    redemption_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    promo_id      BIGINT NOT NULL
                  REFERENCES promo_codes(promo_id)
                  ON DELETE RESTRICT,
    order_id      BIGINT NOT NULL UNIQUE,
    customer_id   BIGINT NOT NULL,
    redeemed_at   TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- The order and customer must match.
    CONSTRAINT fk_redemption_order_customer
        FOREIGN KEY (order_id, customer_id)
        REFERENCES orders (order_id, customer_id)
        ON DELETE RESTRICT
);


-- ============================================================
-- 12. REVIEWS
-- ============================================================

CREATE TABLE IF NOT EXISTS reviews (
    review_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id          BIGINT NOT NULL UNIQUE,
    customer_id       BIGINT NOT NULL,
    restaurant_id     BIGINT NOT NULL,
    rider_id          BIGINT,

    restaurant_rating INT NOT NULL
                       CHECK (restaurant_rating BETWEEN 1 AND 5),
    rider_rating      INT
                       CHECK (rider_rating BETWEEN 1 AND 5),
    comment           TEXT,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Review customer and restaurant must match the order.
    CONSTRAINT fk_review_order_customer_restaurant
        FOREIGN KEY (order_id, customer_id, restaurant_id)
        REFERENCES orders (order_id, customer_id, restaurant_id)
        ON DELETE RESTRICT,

    -- If a rider is reviewed, it must be the rider assigned to the order.
    -- ON UPDATE CASCADE keeps reviews aligned on reassignment (PostgreSQL 17
    -- does not support column lists on ON UPDATE SET NULL).
    CONSTRAINT fk_review_order_rider
        FOREIGN KEY (order_id, rider_id)
        REFERENCES orders (order_id, rider_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CHECK (rider_id IS NOT NULL OR rider_rating IS NULL)
);


-- ============================================================
-- 13. ORDER STATUS EVENTS
-- ============================================================

CREATE TABLE IF NOT EXISTS order_status_events (
    event_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id    BIGINT NOT NULL
                REFERENCES orders(order_id)
                ON DELETE CASCADE,

    from_status TEXT
                CHECK (from_status IN (
                    'placed',
                    'accepted',
                    'preparing',
                    'ready_for_pickup',
                    'picked_up',
                    'delivered',
                    'cancelled'
                )),

    to_status   TEXT NOT NULL
                CHECK (to_status IN (
                    'placed',
                    'accepted',
                    'preparing',
                    'ready_for_pickup',
                    'picked_up',
                    'delivered',
                    'cancelled'
                )),

    actor_type  TEXT NOT NULL
                CHECK (actor_type IN (
                    'customer', 'restaurant', 'rider', 'system'
                )),
    actor_id    BIGINT,

    metadata    JSONB NOT NULL DEFAULT '{}'::jsonb
                CHECK (jsonb_typeof(metadata) = 'object'),

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    CHECK (
        (actor_type = 'system' AND actor_id IS NULL)
        OR
        (actor_type <> 'system' AND actor_id IS NOT NULL)
    )
);


-- ============================================================
-- 14. RIDER LOCATION PINGS
-- ============================================================

CREATE TABLE IF NOT EXISTS rider_location_pings (
    ping_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    rider_id    BIGINT NOT NULL
                REFERENCES riders(rider_id)
                ON DELETE CASCADE,
    order_id    BIGINT
                REFERENCES orders(order_id)
                ON DELETE SET NULL,

    lat         DOUBLE PRECISION NOT NULL
                CHECK (lat BETWEEN -90 AND 90),
    lon         DOUBLE PRECISION NOT NULL
                CHECK (lon BETWEEN -180 AND 180),
    speed_kph   DOUBLE PRECISION
                CHECK (speed_kph >= 0),
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT now()
);


-- ============================================================
-- END OF CORE SCHEMA
-- ============================================================
