# AI Usage Evidence (Part B, Option 1: Multi-Region Online Shopping)

AI tool: Claude (Anthropic) Gemini. Database used to test: MySQL 8.0.

## Prompt 1: initial relational schema

> Design a normalized relational database schema in MySQL 8.0+ for an online shopping platform that supports customers, regional warehouses, product categories, products, inventory per warehouse, customer orders, order line items, and payments. Provide the complete `CREATE TABLE` SQL statements including primary keys, foreign keys, data types, and constraints.

**Output 1:** `sql/01_ai_raw_schema.sql`, exactly as produced. Nine tables: `customers`, `customer_addresses`, `warehouses`, `categories`, `products`, `inventory`, `orders`, `order_items`, `payments`. It includes composite foreign keys so an order can only use addresses owned by its customer, a price snapshot on order lines, a generated `line_total` column, and CHECK constraints.

**Evaluation:**
* Strong: correct entities, many-to-many relationships resolved (inventory, order_items), sensible constraints, and security awareness (`card_last4` instead of a full card number).
* Failure: when run on MySQL 8.0 the script stops at `categories` with `ERROR 3823` (a CHECK cannot use a column that has a foreign key with a cascading action). Changing the action revealed a second error, `ERROR 3818` (a CHECK cannot refer to an AUTO_INCREMENT column). The schema header claimed MySQL 8.0.16+ compatibility, which was misleading.

## Prompt 2: fixing the compatibility error

User message, with the error from MySQL Workbench:

> Error Code: 3823. Column 'parent_category_id' cannot be used in a check constraint 'chk_categories_not_self': needed in a foreign key constraint 'fk_categories_parent' referential action.

Follow-up after the first suggested change did not work:

> even after doing that and deleting last 2 lines, i am getting the errors. fix it

**Output 3:** The AI installed MySQL 8.0 in its environment, reproduced the error, found the second hidden error (3818), and returned corrected files: the FK action changed to `ON UPDATE RESTRICT`, the CHECK removed, and a `BEFORE UPDATE` trigger added to block a category from being its own parent. 

**Evaluation:** The first suggestion (change the action only) was incomplete and did not fix the problem. The fix worked only after the AI ran the script on a real server. The trigger covers updates only, which is enough because a new row cannot reference its own not-yet-assigned id.

## Prompt 3: distributed adaptation and critique

> We plan to deploy this MySQL online shopping schema across multiple geographic regions (e.g., US-East, EU-West, APAC) as a distributed database. Identify potential distributed database bottlenecks in your generated schema (such as primary key collisions, cross-node joins, and global inventory contention) and provide an updated MySQL schema addressing these issues.

**Output 2:** `sql/02_final_schema.sql`. Per its header, the AI: (1) replaced AUTO_INCREMENT keys on customers, customer_addresses, orders, order_items and payments with `CHAR(36)` UUIDs; (2) added a `regions` table and a `region_code` column on customers, warehouses, inventory and orders; (3) added composite foreign keys that tie orders to the customer's region and inventory to the warehouse's region; (4) added regional composite indexes.

> Here is our normalized 3NF MySQL schema (online_shop_schema.sql) for an online shopping platform. We plan to deploy this schema across multiple geographic regions (e.g., CA-WEST, CA-EAST, US-WEST) as a horizontally fragmented distributed database. Identify distributed database issues in the current schema (such as single-node AUTO_INCREMENT primary key collisions, cross-node joins, and missing shard/locality keys) and provide a refactored MySQL 8.0+ schema that supports regional horizontal partitioning while preserving referential integrity.

**Evaluation:**
* Strong: the right problems were identified, and Tests A and B confirm the database rejects cross-region customer and warehouse mismatches.
* Failure: the refactor repeated the same `categories` error (3823), so the flaw was carried forward without being run.
* Incomplete: products, categories and warehouses keep AUTO_INCREMENT keys without stating the single-writer assumption; email is globally UNIQUE (Test M); the regional design is logical only and MySQL cannot partition tables that have foreign keys (Test L); and several business rules are not enforced (Tests F to K).


## Summary of evaluation

The AI produced a good first draft quickly, but neither schema ran without correction, and the "distributed" design was a logical model with several unenforced business rules. Every claim in the reflection was checked by running the scripts.
