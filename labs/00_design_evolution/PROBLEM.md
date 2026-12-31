# Database Design Exercise: Food Delivery Platform

> **Spoiler-free workbook.** There are **no** final table schemas, column lists, or SQL answers in this file.
> Treat it like a real engineering design session or database design interview. Work through **one round at a time**—sketch your answer on paper or in a scratch file (e.g., `MY_DESIGN.md`) before reading the next round.

---

## How to Approach This Exercise

Real engineers rarely invent a finished 15-table schema on the first try. They work iteratively:

1. **Conceptual** — understand the problem, actors, and business rules in plain English (no SQL yet).
2. **Logical** — turn nouns into entities, connect relationships, remove redundancy, and test edge cases.
3. **Physical** — pick PostgreSQL types, constraints, and indexes driven by actual queries.
4. **Scale & Concurrency** — break your own design under simultaneous users and heavy write volume.

**Rule:** Every table, column, and rule you add should exist *only* because a specific requirement below forced you to add it. When you're finished, you'll be able to defend every single decision out loud.

---

## Round 0 — The Blank Page (Conceptual)

### Problem Statement
> *"We are building a food delivery platform. Customers order food from restaurants, and riders deliver it."*

### Before writing any SQL, answer these:
1. Who are the **actors** (people/businesses) in this system?
2. What are the core **things** (objects/events) they create or interact with?
3. Write the relationships in plain sentences using **one / many / optional**:
   - e.g. *"One ___ can ___ zero, one, or many ___."*
4. What **questions** would you ask a product manager or interviewer to clarify scope before designing? *(List at least 5.)*

> **Checkpoint:** Sketch boxes and lines on paper. Do **not** pick data types or indexes yet.

---

## Round 1 — Minimum Viable Product (Logical v1)

### Requirements
- A customer can sign up and browse restaurants.
- A restaurant has a menu of dishes, each with a name and price.
- A customer can place an order from a restaurant.
- A rider can be assigned to deliver an order.
- An order has a current status (for example: placed, preparing, picked up, delivered, cancelled).

### Sketch your v1 design, then try to *break* it:
1. A customer wants **two burgers and one fries** in the same order. Does your design handle that cleanly without duplicating order info or creating `item_1`, `item_2`, `item_3` columns?
2. A customer places an order right now, and **no rider is available yet**. Can your design save that order?
3. A restaurant has a dish that is temporarily sold out—do you delete the dish or keep it? What happens to past orders if you delete it?
4. Can one order belong to two customers? Can one dish belong to two restaurants? Check every relationship's cardinality (`1:1`, `1:N`, `N:M`).

> **Checkpoint:** Revise your sketch to fix anything Round 1 broke.

---

## Round 2 — Time, Change & History (Logical v2)

Now imagine the app has been live for a month. Data starts **changing**.

### New Scenarios
1. **Price change:** Yesterday, Customer A bought a Burger for ₹200. Today, the restaurant raises the Burger price to ₹250.
2. **Multiple & edited addresses:** Customer A delivers to *Home* today and *Office* tomorrow. Next week, they edit their *Home* street address—or delete it.
3. **Menu organization:** Restaurants want to group dishes into sections like *Starters*, *Mains*, *Desserts*—and some big restaurants want **sub-sections** (e.g., *Mains → Burgers*).
4. **Growth referrals:** Marketing wants to track which existing customer referred a new customer.

### Questions to answer:
1. For each piece of data, ask: **"If this changes tomorrow, should yesterday's order change too?"**
   - Which values should be **linked** (referenced)?
   - Which values should be **copied at order time** (frozen snapshot)?
2. How do you model a hierarchy (like category → sub-category, or customer → referrer) without creating separate tables for every depth level?
3. Where could redundant data accidentally cause **update anomalies** (updating the same fact in two places and forgetting one)?

> **Checkpoint:** Update your design so historical receipts never silently change.

---

## Round 3 — Real-World Business Workflows (Logical v3)

Product now asks for the features required to actually run the business:

### New Requirements
1. **Payments:** A customer's card payment fails, they retry with UPI, and later support issues a partial or full refund. Network retries can also hit the "Pay" button twice.
2. **Order lifecycle history:** Support and ops need to know *every* status change an order went through, *when* it happened, *who* triggered it (customer, restaurant, rider, or system), and how long prep and delivery took.
3. **Dish customizations:** A pizza has sizes (S/M/L), crust types, and extra toppings. A biryani has spice level and add-ons. Every restaurant structures options differently—and we need to record the exact choices the customer picked.
4. **Promotions:** Marketing launches promo codes with a minimum order amount, an active date/time window, a maximum total number of redemptions, and a rule that one order can use at most one promo.
5. **Reviews:** After delivery, a customer can leave at most one review per order, rating the restaurant (1–5) and optionally rating the rider (1–5), plus a text comment.

### Questions to answer:
1. Why does storing a single `payment_status` column on the order break down under retries and refunds?
2. How do you prevent a duplicate HTTP request from creating **two identical orders** or charging the customer **twice**?
3. Why is keeping *both* the order's current status *and* a separate timeline of status changes often better than keeping only one?
4. For dish customizations: what are the trade-offs between **strict normalized tables** vs. **semi-structured data**? Which parts should stay regular columns (because you join/sum/constrain them) and which parts fit a flexible document?
5. How do you express "at most one review per order" and "at most one promo per order" structurally so bad app code can't violate them?

> **Checkpoint:** Update your design so every single requirement above works cleanly.

---

## Round 4 — Physical Design & Access Patterns (PostgreSQL)

Now translate your logical design into a real **PostgreSQL** schema—**and** pressure-test it against real queries.

### Design Decisions to Make
1. **Data types:**
   - What type will you use for **money**—and which type should you *never* use?
   - What type will you use for **dates/timestamps** across time zones?
   - What will you use for **unique IDs** (auto-incrementing integers vs. UUIDs), and what are the trade-offs?
   - How will you restrict **status / enum-like values**? (Compare fixed enum types vs. text + check constraint vs. lookup tables.)
2. **Database-enforced rules (invariants):**
   - Which columns must be `NOT NULL`?
   - Which values must be `UNIQUE` (think about case sensitivity on emails!)?
   - Which numeric or text rules belong in `CHECK` constraints?
   - What should happen on `DELETE` for every foreign key (cascade, set null, or block)?
3. **Query-first thinking:**
   Write down in plain English the **top 8 queries** your app will run most often (customer browsing, checkout, rider dispatch, order history, search, restaurant reporting, location lookup, support lookup).
   - For each query: **which columns do you filter, sort, or join on?**
   - **Bonus:** Notice which queries are *exact matches*, *ranges*, *text search*, *flexible option filters*, or *geographic distance*.

> **Checkpoint:** Write out your draft DDL (even rough pseudo-SQL) and your list of top queries.

---

## Round 5 — Concurrency, Failure Modes & Scale

Pretend it's Friday dinner peak: **100,000 orders/day**, **5,000 active riders**, and **50× more browsing than ordering**.

### Stress Scenarios (Find What Breaks!)
1. **Double rider assignment:** Two riders tap *"Accept"* on the exact same waiting order at the exact same millisecond.
2. **Promo race condition:** A promo code has a limit of `100` uses. `99` are used. Two customers check out simultaneously.
3. **The GPS firehose:** Every active rider sends their `(latitude, longitude, speed, timestamp)` every **5 seconds**.
   - *Quick math:* `5,000 riders × 12 pings/min × 60 min × 8 peak hours = ?` rows/day!
   - What happens if you constantly `UPDATE` one row per rider in PostgreSQL?
   - What happens if you `INSERT` every ping forever into one giant table?
4. **Heavy browsing vs. live ordering:** Thousands of customers search menus and check past orders at the same time other customers place live orders.
5. **Overlapping schedules:** Operations wants to guarantee a rider can never be scheduled for two overlapping shifts, and a restaurant can't accidentally record conflicting blackout windows.
6. **Bulk data ingestion:** You need to import 1 million historical GPS pings or a huge CSV catalog update from Python quickly without choking the database.

### Questions to answer:
1. Where does **read vs. write temperature** split your tables? (Which tables are small/read-heavy, transactional/strict, or huge/append-only?)
2. Which concurrency bugs need **atomic updates, locking, or isolation rules**—not just "check in Python, then insert"?
3. Which tables will grow **unbounded** over months/years, and how will you keep queries and cleanup fast?
4. Which parts belong in PostgreSQL itself, and when would you introduce **caching, pooling, or read replicas**?

---

## Stretch Prompts (After Round 5)

Pick any of these to test how well your design adapts to surprise requirements (just like an interview curveball!):
1. **Fees & tips breakdown:** Subtotal, delivery fee, platform fee, tax, discount, and rider tip—where should they live, and how do you handle tip edits after delivery?
2. **Multi-restaurant group orders:** Friends want to order from *two different restaurants* and pay once. What breaks in your current design?
3. **Scheduled delivery:** Customers want to order at 2 PM for delivery between 7:00–7:30 PM.
4. **Limited daily stock:** A bakery only makes 20 sourdough loaves a day. How do you prevent selling loaf #21?

---

## Self-Review Before Comparing

Before opening the reference walkthrough (`README.md` / `v1`–`v4.sql`), check your own design against these questions:
- [ ] Can I trace one full order from *browse → checkout → payment failure → retry → rider accept → pickup → delivery → review* without inventing missing columns?
- [ ] Can I mutate a dish price and a customer's saved address without altering yesterday's receipt?
- [ ] Can I explain **why** every single table in my diagram exists?
- [ ] Did I spot at least 2 concurrency races and 1 unbounded growth table?
- [ ] Did I list real queries before deciding on indexes?

When you're ready, we can either **review your design together** (I'll give honest interviewer feedback) or build out `v1`–`v4.sql` and compare!
