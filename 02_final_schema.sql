-- =====================================================================
-- 02_final_schema.sql
-- Distributed Online Shopping Platform: Refined MySQL 8.0.16+ Schema
-- Changes from 01_ai_raw_schema.sql:
--   1. Replaced single-node AUTO_INCREMENT PKs on high-volume entities
--      (customers, customer_addresses, orders, order_items, payments)
--      with CHAR(36) UUIDs to prevent cross-region ID collisions.
--   2. Added explicit `regions` lookup table and denormalized `region_code`
--      onto `customers`, `warehouses`, `inventory`, and `orders` to enable
--      co-located horizontal fragmentation (sharding) by geographic region.
--   3. Added composite foreign keys ensuring orders and inventory rows
--      align with regional partition boundaries where appropriate.
--   4. Added composite indexes optimized for regional order & stock queries.
--   5. MySQL compatibility fix: categories FK uses ON UPDATE RESTRICT and the
--      self-parent CHECK was replaced by a trigger (MySQL errors 3818 and 3823).
-- =====================================================================

CREATE DATABASE IF NOT EXISTS distributed_online_shop
    DEFAULT CHARACTER SET utf8mb4
    DEFAULT COLLATE utf8mb4_0900_ai_ci;

USE distributed_online_shop;

-- ---------------------------------------------------------------------
-- 0. regions (reference/replicated table across all shards)
-- ---------------------------------------------------------------------
CREATE TABLE regions (
    region_code     VARCHAR(16)      NOT NULL,          -- e.g., 'CA-WEST', 'CA-EAST', 'US-WEST'
    region_name     VARCHAR(100)     NOT NULL,
    default_currency CHAR(3)         NOT NULL DEFAULT 'CAD',
    PRIMARY KEY (region_code)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 1. customers (horizontally fragmented by region_code; UUID PK)
-- ---------------------------------------------------------------------
CREATE TABLE customers (
    customer_id     CHAR(36)         NOT NULL,
    region_code     VARCHAR(16)      NOT NULL,
    email           VARCHAR(255)     NOT NULL,
    password_hash   VARCHAR(255)     NOT NULL,
    first_name      VARCHAR(100)     NOT NULL,
    last_name       VARCHAR(100)     NOT NULL,
    phone           VARCHAR(30)      NULL,
    is_active       BOOLEAN          NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP
                                     ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (customer_id),
    UNIQUE KEY uq_customers_email (email),
    UNIQUE KEY uq_customer_region (customer_id, region_code),
    KEY idx_customers_region (region_code),
    CONSTRAINT fk_customers_region
        FOREIGN KEY (region_code) REFERENCES regions (region_code)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_customers_email CHECK (email LIKE '%_@_%._%')
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 2. customer_addresses (co-located with customers; UUID PK)
-- ---------------------------------------------------------------------
CREATE TABLE customer_addresses (
    address_id      CHAR(36)         NOT NULL,
    customer_id     CHAR(36)         NOT NULL,
    label           VARCHAR(50)      NULL,
    recipient_name  VARCHAR(200)     NOT NULL,
    address_line1   VARCHAR(255)     NOT NULL,
    address_line2   VARCHAR(255)     NULL,
    city            VARCHAR(100)     NOT NULL,
    state_province  VARCHAR(100)     NOT NULL,
    postal_code     VARCHAR(20)      NOT NULL,
    country_code    CHAR(2)          NOT NULL,
    is_default      BOOLEAN          NOT NULL DEFAULT FALSE,
    created_at      TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (address_id),
    UNIQUE KEY uq_address_customer (address_id, customer_id),
    KEY idx_addresses_customer (customer_id),
    CONSTRAINT fk_addresses_customer
        FOREIGN KEY (customer_id) REFERENCES customers (customer_id)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 3. warehouses (assigned to a geographic region)
-- ---------------------------------------------------------------------
CREATE TABLE warehouses (
    warehouse_id    INT UNSIGNED     NOT NULL AUTO_INCREMENT,
    region_code     VARCHAR(16)      NOT NULL,
    code            VARCHAR(20)      NOT NULL,
    name            VARCHAR(150)     NOT NULL,
    address_line1   VARCHAR(255)     NOT NULL,
    address_line2   VARCHAR(255)     NULL,
    city            VARCHAR(100)     NOT NULL,
    state_province  VARCHAR(100)     NOT NULL,
    postal_code     VARCHAR(20)      NOT NULL,
    country_code    CHAR(2)          NOT NULL,
    is_active       BOOLEAN          NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (warehouse_id),
    UNIQUE KEY uq_warehouses_code (code),
    UNIQUE KEY uq_warehouse_region (warehouse_id, region_code),
    KEY idx_warehouses_region (region_code),
    CONSTRAINT fk_warehouses_region
        FOREIGN KEY (region_code) REFERENCES regions (region_code)
        ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 4. categories (global catalog metadata, replicated across nodes)
-- ---------------------------------------------------------------------
CREATE TABLE categories (
    category_id         INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    parent_category_id  INT UNSIGNED  NULL,
    name                VARCHAR(100)  NOT NULL,
    slug                VARCHAR(120)  NOT NULL,
    description         TEXT          NULL,
    PRIMARY KEY (category_id),
    UNIQUE KEY uq_categories_slug (slug),
    KEY idx_categories_parent (parent_category_id),
    CONSTRAINT fk_categories_parent
        FOREIGN KEY (parent_category_id) REFERENCES categories (category_id)
        ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB;

-- MySQL rejects a CHECK on an AUTO_INCREMENT column and on a column used by a foreign key
-- with a cascading action (Errors 3818 and 3823), so "a category cannot be its own parent"
-- is enforced with a trigger instead.
DELIMITER //
CREATE TRIGGER trg_categories_not_self_upd
BEFORE UPDATE ON categories
FOR EACH ROW
BEGIN
    IF NEW.parent_category_id IS NOT NULL AND NEW.parent_category_id = NEW.category_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A category cannot be its own parent';
    END IF;
END//
DELIMITER ;

-- ---------------------------------------------------------------------
-- 5. products (global catalog metadata, replicated across nodes)
-- ---------------------------------------------------------------------
CREATE TABLE products (
    product_id      BIGINT UNSIGNED  NOT NULL AUTO_INCREMENT,
    category_id     INT UNSIGNED     NOT NULL,
    sku             VARCHAR(64)      NOT NULL,
    name            VARCHAR(255)     NOT NULL,
    description     TEXT             NULL,
    unit_price      DECIMAL(10,2)    NOT NULL,
    weight_kg       DECIMAL(8,3)     NULL,
    is_active       BOOLEAN          NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP
                                     ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (product_id),
    UNIQUE KEY uq_products_sku (sku),
    KEY idx_products_category (category_id),
    KEY idx_products_name (name),
    CONSTRAINT fk_products_category
        FOREIGN KEY (category_id) REFERENCES categories (category_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_products_price  CHECK (unit_price >= 0),
    CONSTRAINT chk_products_weight CHECK (weight_kg IS NULL OR weight_kg >= 0)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 6. inventory (fragmented by region_code via composite FK to warehouses)
-- ---------------------------------------------------------------------
CREATE TABLE inventory (
    warehouse_id       INT UNSIGNED     NOT NULL,
    product_id         BIGINT UNSIGNED  NOT NULL,
    region_code        VARCHAR(16)      NOT NULL,
    quantity_on_hand   INT UNSIGNED     NOT NULL DEFAULT 0,
    quantity_reserved  INT UNSIGNED     NOT NULL DEFAULT 0,
    reorder_level      INT UNSIGNED     NOT NULL DEFAULT 0,
    last_restocked_at  TIMESTAMP        NULL,
    updated_at         TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP
                                        ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (warehouse_id, product_id),
    KEY idx_inventory_region_product (region_code, product_id),
    CONSTRAINT fk_inventory_warehouse_region
        FOREIGN KEY (warehouse_id, region_code)
        REFERENCES warehouses (warehouse_id, region_code)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_inventory_product
        FOREIGN KEY (product_id) REFERENCES products (product_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_inventory_reserved
        CHECK (quantity_reserved <= quantity_on_hand)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 7. orders (co-located with customer shard via region_code; UUID PK)
-- ---------------------------------------------------------------------
CREATE TABLE orders (
    order_id             CHAR(36)         NOT NULL,
    customer_id          CHAR(36)         NOT NULL,
    region_code          VARCHAR(16)      NOT NULL,
    shipping_address_id  CHAR(36)         NOT NULL,
    billing_address_id   CHAR(36)         NOT NULL,
    status               ENUM('pending','confirmed','processing','shipped',
                              'delivered','cancelled','refunded')
                                          NOT NULL DEFAULT 'pending',
    currency_code        CHAR(3)          NOT NULL DEFAULT 'CAD',
    subtotal_amount      DECIMAL(12,2)    NOT NULL DEFAULT 0.00,
    discount_amount      DECIMAL(12,2)    NOT NULL DEFAULT 0.00,
    tax_amount           DECIMAL(12,2)    NOT NULL DEFAULT 0.00,
    shipping_amount      DECIMAL(12,2)    NOT NULL DEFAULT 0.00,
    total_amount         DECIMAL(12,2)    NOT NULL DEFAULT 0.00,
    placed_at            TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at           TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP
                                          ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (order_id),
    KEY idx_orders_region_date (region_code, placed_at),
    KEY idx_orders_customer_date (customer_id, placed_at),
    KEY idx_orders_status (status),
    CONSTRAINT fk_orders_customer_region
        FOREIGN KEY (customer_id, region_code)
        REFERENCES customers (customer_id, region_code)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_orders_shipping_address
        FOREIGN KEY (shipping_address_id, customer_id)
        REFERENCES customer_addresses (address_id, customer_id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_orders_billing_address
        FOREIGN KEY (billing_address_id, customer_id)
        REFERENCES customer_addresses (address_id, customer_id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT chk_orders_amounts_nonneg CHECK (
        subtotal_amount >= 0 AND discount_amount >= 0 AND tax_amount >= 0
        AND shipping_amount >= 0 AND total_amount >= 0),
    CONSTRAINT chk_orders_total CHECK (
        total_amount = subtotal_amount - discount_amount
                       + tax_amount + shipping_amount)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 8. order_items (UUID PK; fulfilled from regional warehouse)
-- ---------------------------------------------------------------------
CREATE TABLE order_items (
    order_item_id   CHAR(36)         NOT NULL,
    order_id        CHAR(36)         NOT NULL,
    product_id      BIGINT UNSIGNED  NOT NULL,
    warehouse_id    INT UNSIGNED     NOT NULL,
    quantity        INT UNSIGNED     NOT NULL,
    unit_price      DECIMAL(10,2)    NOT NULL,
    line_total      DECIMAL(12,2)    GENERATED ALWAYS AS (quantity * unit_price) STORED,
    PRIMARY KEY (order_item_id),
    UNIQUE KEY uq_order_item_line (order_id, product_id, warehouse_id),
    KEY idx_order_items_product (product_id),
    KEY idx_order_items_inventory (warehouse_id, product_id),
    CONSTRAINT fk_order_items_order
        FOREIGN KEY (order_id) REFERENCES orders (order_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_order_items_product
        FOREIGN KEY (product_id) REFERENCES products (product_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_order_items_inventory
        FOREIGN KEY (warehouse_id, product_id)
        REFERENCES inventory (warehouse_id, product_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_order_items_qty   CHECK (quantity > 0),
    CONSTRAINT chk_order_items_price CHECK (unit_price >= 0)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 9. payments (UUID PK; supports retries, split pay, refunds)
-- ---------------------------------------------------------------------
CREATE TABLE payments (
    payment_id             CHAR(36)         NOT NULL,
    order_id               CHAR(36)         NOT NULL,
    payment_method         ENUM('credit_card','debit_card','paypal',
                                'bank_transfer','gift_card')
                                            NOT NULL,
    payment_type           ENUM('charge','refund')
                                            NOT NULL DEFAULT 'charge',
    status                 ENUM('pending','authorized','captured',
                                'failed','cancelled')
                                            NOT NULL DEFAULT 'pending',
    amount                 DECIMAL(12,2)    NOT NULL,
    currency_code          CHAR(3)          NOT NULL DEFAULT 'CAD',
    transaction_reference  VARCHAR(100)     NULL,
    card_last4             CHAR(4)          NULL,
    paid_at                TIMESTAMP        NULL,
    created_at             TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (payment_id),
    UNIQUE KEY uq_payments_txn_ref (transaction_reference),
    KEY idx_payments_order (order_id),
    KEY idx_payments_status (status),
    CONSTRAINT fk_payments_order
        FOREIGN KEY (order_id) REFERENCES orders (order_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_payments_amount CHECK (amount > 0),
    CONSTRAINT chk_payments_last4  CHECK (card_last4 IS NULL OR card_last4 REGEXP '^[0-9]{4}$')
) ENGINE=InnoDB;
