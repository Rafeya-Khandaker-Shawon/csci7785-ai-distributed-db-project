-- =====================================================================
-- 04_test_queries.sql
-- Verification Queries & Constraint Edge-Case Tests for distributed_online_shop
-- =====================================================================

USE distributed_online_shop;

-- =====================================================================
-- PART 1: FUNCTIONAL & SHARD-LOCALITY VERIFICATION QUERIES
-- =====================================================================

-- 1. Verify record counts across all tables
SELECT 'regions' AS table_name, COUNT(*) AS row_count FROM regions
UNION ALL SELECT 'customers', COUNT(*) FROM customers
UNION ALL SELECT 'customer_addresses', COUNT(*) FROM customer_addresses
UNION ALL SELECT 'warehouses', COUNT(*) FROM warehouses
UNION ALL SELECT 'categories', COUNT(*) FROM categories
UNION ALL SELECT 'products', COUNT(*) FROM products
UNION ALL SELECT 'inventory', COUNT(*) FROM inventory
UNION ALL SELECT 'orders', COUNT(*) FROM orders
UNION ALL SELECT 'order_items', COUNT(*) FROM order_items
UNION ALL SELECT 'payments', COUNT(*) FROM payments;

-- 2. Single-Shard Regional Order Summary (No cross-region joins required)
-- Demonstrates co-located horizontal fragmentation for 'CA-WEST'
SELECT
    o.region_code,
    o.order_id,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    o.status,
    o.total_amount,
    o.currency_code,
    p.payment_method,
    p.status AS payment_status
FROM orders o
JOIN customers c
    ON o.customer_id = c.customer_id AND o.region_code = c.region_code
LEFT JOIN payments p
    ON o.order_id = p.order_id
WHERE o.region_code = 'CA-WEST';

-- 3. Regional Inventory Availability & Available-to-Promise (ATP) Stock
SELECT
    i.region_code,
    w.code AS warehouse_code,
    pr.sku,
    pr.name AS product_name,
    i.quantity_on_hand,
    i.quantity_reserved,
    (i.quantity_on_hand - i.quantity_reserved) AS available_to_promise
FROM inventory i
JOIN warehouses w
    ON i.warehouse_id = w.warehouse_id AND i.region_code = w.region_code
JOIN products pr
    ON i.product_id = pr.product_id
ORDER BY i.region_code, pr.sku;

-- 4. Line-Item Fulfillment & Generated Column Verification
SELECT
    o.order_id,
    o.region_code AS order_region,
    w.code AS fulfilling_warehouse,
    w.region_code AS warehouse_region,
    pr.sku,
    oi.quantity,
    oi.unit_price,
    oi.line_total
FROM order_items oi
JOIN orders o ON oi.order_id = o.order_id
JOIN warehouses w ON oi.warehouse_id = w.warehouse_id
JOIN products pr ON oi.product_id = pr.product_id;


-- =====================================================================
-- PART 2: NEGATIVE CONSTRAINT & REFERENTIAL INTEGRITY TESTS
-- Run these individually to confirm MySQL 8.0.16+ rejects invalid data.
-- Each statement below is EXPECTED TO FAIL with an error.
-- =====================================================================

-- Test A: Cross-Region Order Partition Violation (Composite FK fk_orders_customer_region)
-- Customer 11111111-1111-1111-1111-111111111101 belongs to 'CA-WEST', NOT 'CA-EAST'.
-- Expected Error: ERROR 1452 (23000): Cannot add or update a child row: a foreign key constraint fails
/*
INSERT INTO orders (
    order_id, customer_id, region_code, shipping_address_id, billing_address_id,
    status, currency_code, subtotal_amount, discount_amount, tax_amount, shipping_amount, total_amount
) VALUES (
    '33333333-3333-3333-3333-333333333399',
    '11111111-1111-1111-1111-111111111101',
    'CA-EAST',
    '22222222-2222-2222-2222-222222222201',
    '22222222-2222-2222-2222-222222222201',
    'pending', 'CAD', 100.00, 0.00, 12.00, 0.00, 112.00
);
*/

-- Test B: Mismatched Warehouse Region in Inventory (Composite FK fk_inventory_warehouse_region)
-- Warehouse 1 is in 'CA-WEST', so inserting it under 'US-WEST' must fail.
-- Expected Error: ERROR 1452 (23000): Cannot add or update a child row: a foreign key constraint fails
/*
INSERT INTO inventory (warehouse_id, product_id, region_code, quantity_on_hand, quantity_reserved)
VALUES (1, 103, 'US-WEST', 50, 0);
*/

-- Test C: Reserved Stock Exceeding Quantity on Hand (CHECK constraint chk_inventory_reserved)
-- Expected Error: ERROR 3819 (HY000): Check constraint 'chk_inventory_reserved' is violated.
/*
UPDATE inventory
SET quantity_reserved = 999
WHERE warehouse_id = 1 AND product_id = 101;
*/

-- Test D: Order Arithmetic Mismatch (CHECK constraint chk_orders_total)
-- 100.00 - 0.00 + 12.00 + 5.00 = 117.00, but total_amount is set to 99.99.
-- Expected Error: ERROR 3819 (HY000): Check constraint 'chk_orders_total' is violated.
/*
INSERT INTO orders (
    order_id, customer_id, region_code, shipping_address_id, billing_address_id,
    status, currency_code, subtotal_amount, discount_amount, tax_amount, shipping_amount, total_amount
) VALUES (
    '33333333-3333-3333-3333-333333333398',
    '11111111-1111-1111-1111-111111111101',
    'CA-WEST',
    '22222222-2222-2222-2222-222222222201',
    '22222222-2222-2222-2222-222222222201',
    'pending', 'CAD', 100.00, 0.00, 12.00, 5.00, 99.99
);
*/

-- Test E: Invalid Card Last-4 Digits (CHECK constraint chk_payments_last4)
-- Expected Error: ERROR 3819 (HY000): Check constraint 'chk_payments_last4' is violated.
/*
INSERT INTO payments (
    payment_id, order_id, payment_method, payment_type, status, amount, currency_code, card_last4
) VALUES (
    '55555555-5555-5555-5555-555555555599',
    '33333333-3333-3333-3333-333333333301',
    'credit_card', 'charge', 'pending', 50.00, 'CAD', '12AB'
);
*/
-- Test F: Cross-region fulfillment is NOT blocked (known limitation)
-- A CA-WEST order is filled from the US-WEST warehouse and MySQL accepts it.
/*
INSERT INTO orders (order_id, customer_id, region_code, shipping_address_id, billing_address_id,
                    subtotal_amount, total_amount)
VALUES ('33333333-3333-3333-3333-333333333390', '11111111-1111-1111-1111-111111111101', 'CA-WEST',
        '22222222-2222-2222-2222-222222222201', '22222222-2222-2222-2222-222222222201', 139.50, 139.50);

INSERT INTO order_items (order_item_id, order_id, product_id, warehouse_id, quantity, unit_price)
VALUES ('44444444-4444-4444-4444-444444444490', '33333333-3333-3333-3333-333333333390',
        102, 3, 1, 139.50);
*/