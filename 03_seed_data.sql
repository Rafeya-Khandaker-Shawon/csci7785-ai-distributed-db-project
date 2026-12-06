-- =====================================================================
-- 03_seed_data.sql
-- Sample Multi-Region Data for distributed_online_shop
-- =====================================================================

USE distributed_online_shop;

-- 1. Regions
INSERT INTO regions (region_code, region_name, default_currency) VALUES
('CA-WEST', 'Canada West (British Columbia)', 'CAD'),
('CA-EAST', 'Canada East (Ontario)', 'CAD'),
('US-WEST', 'United States West (Washington)', 'USD');

-- 2. Customers (UUID PKs)
INSERT INTO customers (customer_id, region_code, email, password_hash, first_name, last_name, phone) VALUES
('11111111-1111-1111-1111-111111111101', 'CA-WEST', 'sarah.chen@example.ca', '$2b$12$hashSample01', 'Sarah', 'Chen', '+1-604-555-0101'),
('11111111-1111-1111-1111-111111111102', 'CA-EAST', 'liam.oconnor@example.ca', '$2b$12$hashSample02', 'Liam', 'OConnor', '+1-416-555-0102'),
('11111111-1111-1111-1111-111111111103', 'US-WEST', 'maya.patel@example.com', '$2b$12$hashSample03', 'Maya', 'Patel', '+1-206-555-0103');

-- 3. Customer Addresses
INSERT INTO customer_addresses (address_id, customer_id, label, recipient_name, address_line1, city, state_province, postal_code, country_code, is_default) VALUES
('22222222-2222-2222-2222-222222222201', '11111111-1111-1111-1111-111111111101', 'Home', 'Sarah Chen', '4500 Kingsway', 'Burnaby', 'BC', 'V5H 2A9', 'CA', TRUE),
('22222222-2222-2222-2222-222222222202', '11111111-1111-1111-1111-111111111102', 'Home', 'Liam OConnor', '200 Bay Street', 'Toronto', 'ON', 'M5J 2J2', 'CA', TRUE),
('22222222-2222-2222-2222-222222222203', '11111111-1111-1111-1111-111111111103', 'Office', 'Maya Patel', '400 Pine Street', 'Seattle', 'WA', '98101', 'US', TRUE);

-- 4. Regional Warehouses
INSERT INTO warehouses (warehouse_id, region_code, code, name, address_line1, city, state_province, postal_code, country_code) VALUES
(1, 'CA-WEST', 'WH-BC-01', 'Vancouver Fulfillment Hub', '8800 River Road', 'Richmond', 'BC', 'V6X 1Y6', 'CA'),
(2, 'CA-EAST', 'WH-ON-01', 'Toronto Fulfillment Hub', '5500 Dixie Road', 'Mississauga', 'ON', 'L4W 4N3', 'CA'),
(3, 'US-WEST', 'WH-WA-01', 'Seattle Fulfillment Hub', '1200 Airport Way S', 'Seattle', 'WA', '98134', 'US');

-- 5. Categories
INSERT INTO categories (category_id, parent_category_id, name, slug, description) VALUES
(1, NULL, 'Electronics', 'electronics', 'Consumer electronics and accessories'),
(2, 1, 'Audio', 'audio', 'Headphones, earbuds, and speakers'),
(3, 1, 'Computer Peripherals', 'computer-peripherals', 'Keyboards, mice, and docks');

-- 6. Products
INSERT INTO products (product_id, category_id, sku, name, description, unit_price, weight_kg) VALUES
(101, 2, 'SKU-ANC-700', 'Noise-Cancelling Wireless Headphones', 'Over-ear Bluetooth 5.3 ANC headphones', 249.99, 0.285),
(102, 3, 'SKU-MECH-84', '75% Mechanical Keyboard', 'Hot-swappable wireless mechanical keyboard', 139.50, 0.780),
(103, 3, 'SKU-DOCK-11', 'USB-C 11-in-1 Docking Station', 'Dual 4K HDMI and 100W PD hub', 89.00, 0.210);

-- 7. Regional Inventory
INSERT INTO inventory (warehouse_id, product_id, region_code, quantity_on_hand, quantity_reserved, reorder_level, last_restocked_at) VALUES
(1, 101, 'CA-WEST', 120, 5, 20, '2026-11-20 09:00:00'),
(1, 102, 'CA-WEST', 85, 2, 15, '2026-11-22 14:30:00'),
(2, 101, 'CA-EAST', 200, 10, 30, '2026-11-21 11:00:00'),
(2, 103, 'CA-EAST', 150, 4, 25, '2026-11-25 16:00:00'),
(3, 102, 'US-WEST', 95, 3, 15, '2026-11-24 10:15:00'),
(3, 103, 'US-WEST', 110, 0, 20, '2026-11-26 08:45:00');

-- 8. Orders (co-located in customer's region_code)
INSERT INTO orders (order_id, customer_id, region_code, shipping_address_id, billing_address_id, status, currency_code, subtotal_amount, discount_amount, tax_amount, shipping_amount, total_amount) VALUES
('33333333-3333-3333-3333-333333333301', '11111111-1111-1111-1111-111111111101', 'CA-WEST',
 '22222222-2222-2222-2222-222222222201', '22222222-2222-2222-2222-222222222201',
 'delivered', 'CAD', 389.49, 20.00, 44.34, 0.00, 413.83),
('33333333-3333-3333-3333-333333333302', '11111111-1111-1111-1111-111111111102', 'CA-EAST',
 '22222222-2222-2222-2222-222222222202', '22222222-2222-2222-2222-222222222202',
 'shipped', 'CAD', 89.00, 0.00, 11.57, 9.99, 110.56);

-- 9. Order Items
INSERT INTO order_items (order_item_id, order_id, product_id, warehouse_id, quantity, unit_price) VALUES
('44444444-4444-4444-4444-444444444401', '33333333-3333-3333-3333-333333333301', 101, 1, 1, 249.99),
('44444444-4444-4444-4444-444444444402', '33333333-3333-3333-3333-333333333301', 102, 1, 1, 139.50),
('44444444-4444-4444-4444-444444444403', '33333333-3333-3333-3333-333333333302', 103, 2, 1, 89.00);

-- 10. Payments
INSERT INTO payments (payment_id, order_id, payment_method, payment_type, status, amount, currency_code, transaction_reference, card_last4, paid_at) VALUES
('55555555-5555-5555-5555-555555555501', '33333333-3333-3333-3333-333333333301', 'credit_card', 'charge', 'captured', 413.83, 'CAD', 'TXN-CAW-90001', '4242', '2026-11-28 10:05:00'),
('55555555-5555-5555-5555-555555555502', '33333333-3333-3333-3333-333333333302', 'paypal', 'charge', 'captured', 110.56, 'CAD', 'TXN-CAE-90002', NULL, '2026-11-29 15:20:00');
