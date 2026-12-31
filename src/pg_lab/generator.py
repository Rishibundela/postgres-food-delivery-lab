"""Deterministic streaming COPY synthetic data generator for the Food Delivery schema."""

from __future__ import annotations

import json
import random
import re
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from decimal import Decimal, ROUND_HALF_UP
from typing import Any

import psycopg
from faker import Faker
from rich.console import Console
from rich.table import Table

from pg_lab.db import connect_sync

console = Console()


@dataclass(frozen=True, slots=True)
class SeedPreset:
    name: str
    customers: int
    restaurants: int
    menu_items: int
    riders: int
    orders: int
    pings_per_order: int


PRESETS: dict[str, SeedPreset] = {
    "tiny": SeedPreset("tiny", customers=500, restaurants=30, menu_items=600, riders=50, orders=2_000, pings_per_order=10),
    "small": SeedPreset("small", customers=10_000, restaurants=200, menu_items=4_000, riders=500, orders=50_000, pings_per_order=10),
    "medium": SeedPreset("medium", customers=50_000, restaurants=500, menu_items=12_000, riders=2_000, orders=500_000, pings_per_order=10),
    "large": SeedPreset("large", customers=200_000, restaurants=1_500, menu_items=35_000, riders=5_000, orders=2_000_000, pings_per_order=10),
}

CITIES: tuple[tuple[str, float, float], ...] = (
    ("Bengaluru", 12.9716, 77.5946),
    ("Mumbai", 19.0760, 72.8777),
    ("Delhi", 28.6139, 77.2090),
)

CUISINES: tuple[str, ...] = (
    "Indian",
    "Biryani",
    "Burgers",
    "Pizza",
    "Chinese",
    "South Indian",
    "Thai",
    "Desserts",
    "Healthy Bowls",
    "Street Food",
)

DISH_NOUNS: dict[str, tuple[str, ...]] = {
    "Indian": ("Paneer Butter Masala", "Dal Makhani", "Garlic Naan", "Chicken Tikka", "Chole Bhature"),
    "Biryani": ("Hyderabadi Biryani", "Mutton Biryani", "Veg Dum Biryani", "Chicken 65 Biryani", "Raita"),
    "Burgers": ("Classic Cheeseburger", "Crispy Chicken Burger", "Smash Double Burger", "Loaded Fries", "Veggie Burger"),
    "Pizza": ("Margherita Pizza", "Pepperoni Pizza", "Farmhouse Pizza", "Garlic Bread", "BBQ Chicken Pizza"),
    "Chinese": ("Hakka Noodles", "Chilli Paneer", "Veg Manchurian", "Fried Rice", "Spring Rolls"),
    "South Indian": ("Masala Dosa", "Idli Sambar", "Medu Vada", "Filter Coffee", "Uttapam"),
    "Thai": ("Pad Thai", "Green Curry", "Red Curry", "Tom Yum Soup", "Mango Sticky Rice"),
    "Desserts": ("Gulab Jamun", "Chocolate Brownie", "Tiramisu", "Rasmalai", "Cheesecake"),
    "Healthy Bowls": ("Quinoa Power Bowl", "Grilled Chicken Salad", "Avocado Toast", "Protein Smoothie", "Buddha Bowl"),
    "Street Food": ("Pani Puri", "Pav Bhaji", "Vada Pav", "Samosa Chaat", "Aloo Tikki"),
}

REVIEW_COMMENTS: tuple[str, ...] = (
    "Hot, fresh, and arrived right on time.",
    "Great flavor and generous portion size.",
    "Tasty food, packaging could be a bit sturdier.",
    "Took slightly longer than expected during dinner rush, still warm.",
    "Best biryani in the neighborhood—will order again!",
    "Missing extra sauce packet, otherwise solid meal.",
    "Super polite rider and smooth doorstep drop-off.",
    "Decent overall, good value with the promo code.",
)

MODIFIER_POOL: list[dict[str, Any]] = [
    {"sizes": ["Regular", "Large"], "spice_levels": ["Mild", "Medium", "Spicy"]},
    {"add_ons": ["Extra Cheese", "Garlic Dip", "Jalapenos"], "cutlery": False},
    {"portion": ["Half", "Full"], "tags": ["bestseller"]},
    {"dietary": ["veg", "gluten_free"], "spice_levels": ["Mild", "Medium"]},
    {"crust": ["Thin", "Hand Tossed", "Cheese Burst"], "toppings": ["Olives", "Onions", "Mushrooms"]},
]

STATUS_STEPS: list[str] = ["placed", "accepted", "preparing", "ready_for_pickup", "picked_up", "delivered"]

SEQUENCE_TABLES: tuple[tuple[str, str], ...] = (
    ("customers", "customer_id"),
    ("customer_addresses", "address_id"),
    ("restaurants", "restaurant_id"),
    ("menu_categories", "category_id"),
    ("menu_items", "item_id"),
    ("riders", "rider_id"),
    ("promo_codes", "promo_id"),
    ("orders", "order_id"),
    ("order_items", "order_item_id"),
    ("payments", "payment_id"),
    ("promo_redemptions", "redemption_id"),
    ("reviews", "review_id"),
    ("order_status_events", "event_id"),
    ("rider_location_pings", "ping_id"),
)


def _slugify(text: str, suffix: int) -> str:
    clean = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
    if not clean:
        clean = "restaurant"
    return f"{clean}-{suffix}"


def _money(val: float | Decimal) -> Decimal:
    return Decimal(str(val)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def _peak_timestamp(rng: random.Random, now_utc: datetime, max_days_back: int = 120) -> datetime:
    """Return a UTC timestamp biased toward lunch (12-14) and dinner (19-22) peaks."""
    days_ago = rng.randint(0, max_days_back)
    base_day = (now_utc - timedelta(days=days_ago)).replace(hour=0, minute=0, second=0, microsecond=0)
    bucket = rng.random()
    if bucket < 0.30:
        hour = rng.randint(12, 14)
    elif bucket < 0.78:
        hour = rng.randint(19, 22)
    else:
        hour = rng.randint(8, 23)
    ts = base_day + timedelta(hours=hour, minutes=rng.randint(0, 59), seconds=rng.randint(0, 59))
    if ts > now_utc - timedelta(minutes=30):
        ts = now_utc - timedelta(minutes=rng.randint(30, 120))
    return ts


def _jitter_coord(rng: random.Random, lat: float, lon: float, spread: float = 0.08) -> tuple[float, float]:
    return (
        round(lat + rng.uniform(-spread, spread), 6),
        round(lon + rng.uniform(-spread, spread), 6),
    )


def _table_counts(conn: psycopg.Connection) -> dict[str, int]:
    counts: dict[str, int] = {}
    with conn.cursor() as cur:
        for table, _ in SEQUENCE_TABLES:
            cur.execute(f"SELECT count(*) FROM {table};")
            counts[table] = cur.fetchone()[0]
    return counts


def _reset_sequences(conn: psycopg.Connection) -> None:
    with conn.cursor() as cur:
        for table, pk_col in SEQUENCE_TABLES:
            cur.execute(
                f"""
                SELECT setval(
                    pg_get_serial_sequence(%s, %s),
                    COALESCE((SELECT max({pk_col}) FROM {table}), 1),
                    (SELECT count(*) > 0 FROM {table})
                );
                """,
                (f"public.{table}", pk_col),
            )


def _build_selected_modifiers(rng: random.Random, modifiers: dict[str, Any]) -> dict[str, Any]:
    selected: dict[str, Any] = {}
    if "sizes" in modifiers:
        selected["size"] = rng.choice(modifiers["sizes"])
    if "spice_levels" in modifiers:
        selected["spice"] = rng.choice(modifiers["spice_levels"])
    if "crust" in modifiers:
        selected["crust"] = rng.choice(modifiers["crust"])
    if "add_ons" in modifiers and rng.random() < 0.5:
        selected["add_on"] = rng.choice(modifiers["add_ons"])
    return selected


def seed_core(
    conn: psycopg.Connection,
    preset_name: str = "tiny",
    seed: int = 42,
    force: bool = False,
) -> dict[str, int]:
    """Seed all 14 core tables deterministically using streaming COPY."""
    if preset_name not in PRESETS:
        raise ValueError(f"Unknown preset '{preset_name}'. Choose from: {', '.join(PRESETS)}")

    preset = PRESETS[preset_name]
    rng = random.Random(seed)
    fake = Faker()
    fake.seed_instance(seed)

    now_utc = datetime.now(timezone.utc)
    start_window = now_utc - timedelta(days=180)
    end_window = now_utc + timedelta(days=180)

    with conn.cursor() as cur:
        cur.execute("SELECT count(*) FROM customers;")
        existing_customers = cur.fetchone()[0]
        if existing_customers > 0 and not force:
            console.print(
                f"[yellow]Skipping seed:[/yellow] customers already has {existing_customers:,} rows "
                "(pass force=True to truncate and reload)."
            )
            return _table_counts(conn)

        if force:
            tables_sql = ", ".join(t for t, _ in SEQUENCE_TABLES)
            cur.execute(f"TRUNCATE TABLE {tables_sql} RESTART IDENTITY CASCADE;")

    # In-memory lightweight lookup maps (tiny/small/medium friendly)
    customer_city_addrs: dict[int, list[dict[str, Any]]] = {}
    restaurant_info: dict[int, dict[str, Any]] = {}
    restaurant_items: dict[int, list[tuple[int, Decimal, dict[str, Any]]]] = {}
    rider_info: list[int] = []
    promos: list[tuple[int, str, Decimal, Decimal, int | None]] = []

    with conn.cursor() as cur:
        # 1. customers
        with cur.copy(
            "COPY customers (customer_id, full_name, email, phone, referred_by_customer_id, created_at) FROM STDIN"
        ) as copy:
            for cid in range(1, preset.customers + 1):
                name = fake.name()
                email = f"user{cid}@example.com"
                phone = f"+91-8000{cid:06d}" if rng.random() < 0.9 else None
                ref_id = rng.randint(1, cid - 1) if cid > 5 and rng.random() < 0.25 else None
                created_at = now_utc - timedelta(days=rng.randint(120, 365))
                copy.write_row((cid, name, email, phone, ref_id, created_at))

        # 2. customer_addresses (1-2 per customer, exactly 1 default)
        addr_id = 0
        with cur.copy(
            "COPY customer_addresses (address_id, customer_id, label, street, city, postal_code, lat, lon, is_default, created_at) FROM STDIN"
        ) as copy:
            for cid in range(1, preset.customers + 1):
                city_name, base_lat, base_lon = rng.choice(CITIES)
                n_addrs = 1 if rng.random() < 0.45 else 2
                labels = ("Home", "Office")
                addrs_for_cust: list[dict[str, Any]] = []
                for j in range(n_addrs):
                    addr_id += 1
                    lat, lon = _jitter_coord(rng, base_lat, base_lon, spread=0.07)
                    street = fake.street_address().replace("\n", " ")
                    postal = fake.postcode()
                    created_at = now_utc - timedelta(days=rng.randint(90, 300))
                    is_default = j == 0
                    copy.write_row(
                        (addr_id, cid, labels[j], street, city_name, postal, lat, lon, is_default, created_at)
                    )
                    addrs_for_cust.append(
                        {
                            "label": labels[j],
                            "street": street,
                            "city": city_name,
                            "postal_code": postal,
                            "lat": lat,
                            "lon": lon,
                        }
                    )
                customer_city_addrs[cid] = addrs_for_cust

        # 3. restaurants
        with cur.copy(
            "COPY restaurants (restaurant_id, name, slug, cuisine, city, lat, lon, is_active, avg_prep_minutes, created_at) FROM STDIN"
        ) as copy:
            for rid in range(1, preset.restaurants + 1):
                city_name, base_lat, base_lon = rng.choice(CITIES)
                cuisine = rng.choice(CUISINES)
                name = f"{fake.last_name()} {cuisine} Kitchen"
                slug = _slugify(name, rid)
                lat, lon = _jitter_coord(rng, base_lat, base_lon, spread=0.05)
                is_active = rng.random() < 0.95
                prep = rng.randint(12, 40)
                created_at = now_utc - timedelta(days=rng.randint(180, 720))
                copy.write_row((rid, name, slug, cuisine, city_name, lat, lon, is_active, prep, created_at))
                restaurant_info[rid] = {"city": city_name, "cuisine": cuisine, "lat": lat, "lon": lon}
                restaurant_items[rid] = []

        # 4. menu_categories (3 top-level + 2 nested sub-categories per restaurant)
        cat_id = 0
        rest_categories: dict[int, list[int]] = {}
        with cur.copy(
            "COPY menu_categories (category_id, restaurant_id, parent_category_id, name, sort_order) FROM STDIN"
        ) as copy:
            for rid in range(1, preset.restaurants + 1):
                top_ids: list[int] = []
                for idx, cname in enumerate(("Starters", "Mains", "Desserts")):
                    cat_id += 1
                    copy.write_row((cat_id, rid, None, cname, idx))
                    top_ids.append(cat_id)
                sub_ids: list[int] = []
                for idx, (parent_idx, cname) in enumerate(((1, "Chef Specials"), (1, "Combos"))):
                    cat_id += 1
                    copy.write_row((cat_id, rid, top_ids[parent_idx], cname, idx + 1))
                    sub_ids.append(cat_id)
                rest_categories[rid] = top_ids + sub_ids

        # 5. menu_items (distributed evenly across restaurants)
        with cur.copy(
            "COPY menu_items (item_id, restaurant_id, category_id, name, description, price, is_available, modifiers, created_at) FROM STDIN"
        ) as copy:
            for item_id in range(1, preset.menu_items + 1):
                rid = ((item_id - 1) % preset.restaurants) + 1
                cuisine = restaurant_info[rid]["cuisine"]
                cat_choice = rng.choice(rest_categories[rid]) if rng.random() < 0.92 else None
                base_dish = rng.choice(DISH_NOUNS[cuisine])
                variant = rng.choice(("Classic", "House", "Spicy", "Crispy", "Special", "Royal"))
                name = f"{variant} {base_dish}"
                desc = f"Freshly prepared {base_dish.lower()} crafted in our {cuisine.lower()} kitchen."
                price = _money(rng.uniform(90, 550))
                is_available = rng.random() < 0.92
                mods = rng.choice(MODIFIER_POOL)
                created_at = now_utc - timedelta(days=rng.randint(120, 500))
                copy.write_row((item_id, rid, cat_choice, name, desc, price, is_available, json.dumps(mods), created_at))
                restaurant_items[rid].append((item_id, price, mods))

        # 6. riders
        with cur.copy(
            "COPY riders (rider_id, full_name, phone, vehicle_type, status, current_lat, current_lon, created_at) FROM STDIN"
        ) as copy:
            for r_id in range(1, preset.riders + 1):
                _, base_lat, base_lon = rng.choice(CITIES)
                name = fake.name()
                phone = f"+91-9000{r_id:06d}"
                vehicle = rng.choice(("bicycle", "scooter", "motorcycle", "car"))
                status = rng.choices(("available", "busy", "offline"), weights=(45, 35, 20), k=1)[0]
                if status == "offline" and rng.random() < 0.35:
                    c_lat, c_lon = None, None
                else:
                    c_lat, c_lon = _jitter_coord(rng, base_lat, base_lon, spread=0.06)
                created_at = now_utc - timedelta(days=rng.randint(120, 600))
                copy.write_row((r_id, name, phone, vehicle, status, c_lat, c_lon, created_at))
                rider_info.append(r_id)

        # 7. promo_codes
        promo_defs = (
            ("WELCOME20", "percent", Decimal("20.00"), Decimal("200.00"), None),
            ("FEAST50", "flat", Decimal("50.00"), Decimal("250.00"), preset.orders),
            ("WEEKEND15", "percent", Decimal("15.00"), Decimal("300.00"), preset.orders),
            ("FLAT100", "flat", Decimal("100.00"), Decimal("450.00"), max(50, preset.orders // 2)),
            ("FREEDEL", "flat", Decimal("40.00"), Decimal("199.00"), None),
            ("LUNCH10", "percent", Decimal("10.00"), Decimal("150.00"), preset.orders),
            ("MIDNIGHT25", "percent", Decimal("25.00"), Decimal("350.00"), max(50, preset.orders // 3)),
            ("COMBO75", "flat", Decimal("75.00"), Decimal("400.00"), preset.orders),
        )
        valid_range = f"[{start_window.isoformat()},{end_window.isoformat()})"
        with cur.copy(
            "COPY promo_codes (promo_id, code, discount_type, discount_value, min_order_amount, max_redemptions, valid_window, is_active) FROM STDIN"
        ) as copy:
            for pid, (code, dtype, dval, min_amt, max_red) in enumerate(promo_defs, start=1):
                copy.write_row((pid, code, dtype, dval, min_amt, max_red, valid_range, True))
                promos.append((pid, dtype, dval, min_amt, max_red))

        # Power-law weights for restaurants (top 20% get majority of orders)
        rest_ids = list(range(1, preset.restaurants + 1))
        rest_weights = [1.0 / ((i + 1) ** 0.75) for i in range(preset.restaurants)]
        promo_used_counts: dict[int, int] = {p[0]: 0 for p in promos}

        # Pre-generate child rows per order in modest buffers to stream cleanly
        order_item_id = 0
        payment_id = 0
        redemption_id = 0
        review_id = 0
        event_id = 0
        ping_id = 0

        # Use separate staged COPY passes by writing orders first, keeping compact tuples for children
        order_item_rows: list[tuple[Any, ...]] = []
        payment_rows: list[tuple[Any, ...]] = []
        redemption_rows: list[tuple[Any, ...]] = []
        review_rows: list[tuple[Any, ...]] = []
        event_rows: list[tuple[Any, ...]] = []
        ping_rows: list[tuple[Any, ...]] = []

        # 8. orders
        with cur.copy(
            """
            COPY orders (
                order_id, customer_id, restaurant_id, rider_id, status,
                subtotal, delivery_fee, discount_amount, tip_amount, total_amount,
                delivery_address, idempotency_key,
                placed_at, accepted_at, picked_up_at, delivered_at, cancelled_at
            ) FROM STDIN
            """
        ) as copy:
            for oid in range(1, preset.orders + 1):
                cid = rng.randint(1, preset.customers)
                rid = rng.choices(rest_ids, weights=rest_weights, k=1)[0]
                addr_snapshot = rng.choice(customer_city_addrs[cid])
                r_meta = restaurant_info[rid]
                placed_at = _peak_timestamp(rng, now_utc)

                status = rng.choices(
                    ("delivered", "cancelled", "picked_up", "ready_for_pickup", "preparing", "accepted", "placed"),
                    weights=(72, 9, 4, 4, 4, 4, 3),
                    k=1,
                )[0]

                needs_rider = status in ("ready_for_pickup", "picked_up", "delivered") or (
                    status == "cancelled" and rng.random() < 0.35
                )
                rider_id = rng.choice(rider_info) if needs_rider else None

                # Build 1-4 line items strictly from restaurant rid
                items_for_rest = restaurant_items[rid]
                n_lines = rng.choices((1, 2, 3, 4), weights=(35, 35, 20, 10), k=1)[0]
                subtotal = Decimal("0.00")
                for _ in range(n_lines):
                    item_id, base_price, mods = rng.choice(items_for_rest)
                    qty = rng.choices((1, 2, 3), weights=(70, 22, 8), k=1)[0]
                    unit_price = base_price
                    subtotal += unit_price * qty
                    order_item_id += 1
                    order_item_rows.append(
                        (
                            order_item_id,
                            oid,
                            rid,
                            item_id,
                            qty,
                            unit_price,
                            json.dumps(_build_selected_modifiers(rng, mods)),
                        )
                    )

                delivery_fee = _money(rng.choice((0, 25, 35, 45)))
                tip_amount = _money(rng.choices((0, 20, 30, 50), weights=(55, 20, 15, 10), k=1)[0])

                discount_amount = Decimal("0.00")
                applied_promo_id: int | None = None
                if rng.random() < 0.22:
                    pid, dtype, dval, min_amt, max_red = rng.choice(promos)
                    if subtotal >= min_amt and (max_red is None or promo_used_counts[pid] < max_red):
                        raw_disc = (subtotal * dval / Decimal("100")) if dtype == "percent" else dval
                        discount_amount = min(_money(raw_disc), subtotal + delivery_fee)
                        if discount_amount > 0:
                            applied_promo_id = pid
                            promo_used_counts[pid] += 1

                total_amount = subtotal + delivery_fee - discount_amount + tip_amount
                idem_key = f"ord-{oid}" if rng.random() < 0.90 else None

                accepted_at = picked_up_at = delivered_at = cancelled_at = None
                if status in ("accepted", "preparing", "ready_for_pickup", "picked_up", "delivered"):
                    accepted_at = placed_at + timedelta(minutes=rng.randint(1, 5))
                if status in ("picked_up", "delivered"):
                    picked_up_at = (accepted_at or placed_at) + timedelta(minutes=rng.randint(12, 30))
                if status == "delivered":
                    delivered_at = (picked_up_at or placed_at) + timedelta(minutes=rng.randint(8, 28))
                if status == "cancelled":
                    cancelled_at = placed_at + timedelta(minutes=rng.randint(2, 20))

                copy.write_row(
                    (
                        oid,
                        cid,
                        rid,
                        rider_id,
                        status,
                        subtotal,
                        delivery_fee,
                        discount_amount,
                        tip_amount,
                        total_amount,
                        json.dumps(addr_snapshot),
                        idem_key,
                        placed_at,
                        accepted_at,
                        picked_up_at,
                        delivered_at,
                        cancelled_at,
                    )
                )

                # 10. payments (skip $0 orders; ~12% have a failed retry first)
                if total_amount > 0:
                    method = rng.choice(("card", "upi", "wallet", "cash"))
                    if rng.random() < 0.12:
                        payment_id += 1
                        payment_rows.append(
                            (
                                payment_id,
                                oid,
                                "card",
                                "failed",
                                total_amount,
                                f"gw-fail-{payment_id}",
                                f"pay-{payment_id}",
                                placed_at + timedelta(seconds=5),
                                None,
                            )
                        )
                    payment_id += 1
                    if status == "cancelled":
                        p_status = "refunded" if rng.random() < 0.7 else "failed"
                        settled = (cancelled_at or placed_at) + timedelta(minutes=2) if p_status == "refunded" else None
                    else:
                        p_status = "succeeded"
                        settled = placed_at + timedelta(seconds=15)
                    payment_rows.append(
                        (
                            payment_id,
                            oid,
                            method,
                            p_status,
                            total_amount,
                            f"gw-{payment_id}",
                            f"pay-{payment_id}",
                            placed_at + timedelta(seconds=10),
                            settled,
                        )
                    )

                # 11. promo_redemptions
                if applied_promo_id is not None:
                    redemption_id += 1
                    redemption_rows.append((redemption_id, applied_promo_id, oid, cid, placed_at))

                # 12. reviews (~45% of delivered orders)
                if status == "delivered" and rng.random() < 0.45:
                    review_id += 1
                    r_rating = rng.choices((1, 2, 3, 4, 5), weights=(3, 5, 12, 35, 45), k=1)[0]
                    rd_rating = rng.choices((2, 3, 4, 5), weights=(4, 10, 34, 52), k=1)[0] if rider_id is not None else None
                    comment = rng.choice(REVIEW_COMMENTS) if rng.random() < 0.8 else None
                    review_rows.append(
                        (
                            review_id,
                            oid,
                            cid,
                            rid,
                            rider_id,
                            r_rating,
                            rd_rating,
                            comment,
                            (delivered_at or placed_at) + timedelta(minutes=rng.randint(5, 180)),
                        )
                    )

                # 13. order_status_events
                ev_time = placed_at
                event_id += 1
                event_rows.append((event_id, oid, None, "placed", "customer", cid, "{}", ev_time))
                if status == "cancelled":
                    event_id += 1
                    actor_type, actor_id = rng.choice((("customer", cid), ("restaurant", rid), ("system", None)))
                    meta = json.dumps({"reason": rng.choice(("changed_mind", "out_of_stock", "timeout"))})
                    event_rows.append(
                        (event_id, oid, "placed", "cancelled", actor_type, actor_id, meta, cancelled_at or ev_time + timedelta(minutes=3))
                    )
                else:
                    target_idx = STATUS_STEPS.index(status)
                    prev = "placed"
                    for nxt in STATUS_STEPS[1 : target_idx + 1]:
                        ev_time = ev_time + timedelta(minutes=rng.randint(2, 8))
                        if nxt in ("accepted", "preparing", "ready_for_pickup"):
                            a_type, a_id = "restaurant", rid
                        elif nxt in ("picked_up", "delivered") and rider_id is not None:
                            a_type, a_id = "rider", rider_id
                        else:
                            a_type, a_id = "system", None
                        event_id += 1
                        event_rows.append((event_id, oid, prev, nxt, a_type, a_id, "{}", ev_time))
                        prev = nxt

                # 14. rider_location_pings
                n_pings = preset.pings_per_order
                ping_rider = rider_id if rider_id is not None else rng.choice(rider_info)
                start_lat, start_lon = r_meta["lat"], r_meta["lon"]
                end_lat, end_lon = addr_snapshot["lat"], addr_snapshot["lon"]
                base_ping_ts = picked_up_at or accepted_at or placed_at
                for k in range(n_pings):
                    frac = k / max(1, n_pings - 1)
                    plat = round(start_lat + (end_lat - start_lat) * frac + rng.uniform(-0.001, 0.001), 6)
                    plon = round(start_lon + (end_lon - start_lon) * frac + rng.uniform(-0.001, 0.001), 6)
                    speed = round(rng.uniform(0, 42), 1)
                    pts = base_ping_ts + timedelta(seconds=k * 30)
                    ping_id += 1
                    ping_rows.append((ping_id, ping_rider, oid if rider_id is not None else None, plat, plon, speed, pts))

        # Stream child tables via COPY
        with cur.copy(
            "COPY order_items (order_item_id, order_id, restaurant_id, item_id, quantity, unit_price, selected_modifiers) FROM STDIN"
        ) as copy:
            for row in order_item_rows:
                copy.write_row(row)

        with cur.copy(
            "COPY payments (payment_id, order_id, method, status, amount, external_ref, idempotency_key, created_at, settled_at) FROM STDIN"
        ) as copy:
            for row in payment_rows:
                copy.write_row(row)

        with cur.copy(
            "COPY promo_redemptions (redemption_id, promo_id, order_id, customer_id, redeemed_at) FROM STDIN"
        ) as copy:
            for row in redemption_rows:
                copy.write_row(row)

        with cur.copy(
            "COPY reviews (review_id, order_id, customer_id, restaurant_id, rider_id, restaurant_rating, rider_rating, comment, created_at) FROM STDIN"
        ) as copy:
            for row in review_rows:
                copy.write_row(row)

        with cur.copy(
            "COPY order_status_events (event_id, order_id, from_status, to_status, actor_type, actor_id, metadata, occurred_at) FROM STDIN"
        ) as copy:
            for row in event_rows:
                copy.write_row(row)

        with cur.copy(
            "COPY rider_location_pings (ping_id, rider_id, order_id, lat, lon, speed_kph, recorded_at) FROM STDIN"
        ) as copy:
            for row in ping_rows:
                copy.write_row(row)

    _reset_sequences(conn)
    conn.commit()
    return _table_counts(conn)


def print_counts(counts: dict[str, int], preset_name: str) -> None:
    table = Table(title=f"Seeded Row Counts (preset: {preset_name})")
    table.add_column("Table", style="cyan")
    table.add_column("Rows", justify="right", style="green")
    for tbl, cnt in counts.items():
        table.add_row(tbl, f"{cnt:,}")
    console.print(table)


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description="Seed the Food Delivery PostgreSQL database.")
    parser.add_argument("--preset", choices=list(PRESETS), default="tiny")
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--force", action="store_true", help="Truncate and reload existing data.")
    args = parser.parse_args()

    with connect_sync() as connection:
        row_counts = seed_core(connection, preset_name=args.preset, seed=args.seed, force=args.force)
    print_counts(row_counts, args.preset)
