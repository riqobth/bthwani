-- +goose Up
INSERT INTO appearance.applications (app, revision, draft, published, published_revision) VALUES
	('customer', 0, NULL, NULL, NULL),
	('merchant', 0, NULL, NULL, NULL),
	('captain', 0, NULL, NULL, NULL),
	('operator', 0, NULL, NULL, NULL),
	('stores', 0, NULL, NULL, NULL);

INSERT INTO catalog.product_categories (id, name_ar, name_en, aliases, active, revision, parent_id, sort_order, icon) OVERRIDING SYSTEM VALUE VALUES
	(1, 'الأغذية والمشروبات', 'Food and beverages', '{}', true, 1, NULL, 10, 'coffee'),
	(2, 'الوجبات الجاهزة', 'Prepared meals', '{}', true, 1, 1, 10, 'shopping-bag'),
	(3, 'الخضروات والفواكه', 'Fruit and vegetables', '{}', true, 1, 1, 20, 'sun'),
	(4, 'الألبان والبيض', 'Dairy and eggs', '{}', true, 1, 1, 30, 'droplet'),
	(5, 'اللحوم والأسماك', 'Meat and fish', '{}', true, 1, 1, 40, 'tag'),
	(6, 'المخبوزات والحلويات', 'Baked goods and sweets', '{}', true, 1, 1, 50, 'coffee'),
	(7, 'المشروبات', 'Drinks', '{}', true, 1, 1, 60, 'droplet'),
	(8, 'الحبوب والبقول', 'Grains and pulses', '{}', true, 1, 1, 70, 'layers'),
	(9, 'الصحة والعناية', 'Health and care', '{}', true, 1, NULL, 20, 'heart'),
	(10, 'الأزياء والإكسسوارات', 'Fashion and accessories', '{}', true, 1, NULL, 30, 'shopping-bag'),
	(11, 'الإلكترونيات', 'Electronics', '{}', true, 1, NULL, 40, 'smartphone'),
	(12, 'المنزل والمطبخ', 'Home and kitchen', '{}', true, 1, NULL, 50, 'home'),
	(13, 'الكتب والقرطاسية', 'Books and stationery', '{}', true, 1, NULL, 60, 'book'),
	(14, 'الألعاب والهوايات', 'Toys and hobbies', '{}', true, 1, NULL, 70, 'star'),
	(15, 'الهدايا والديكور', 'Gifts and decor', '{}', true, 1, NULL, 80, 'gift');

INSERT INTO catalog.product_category_terms (term, category_id) VALUES
	('الاغذية والمشروبات', 1),
	('food and beverages', 1),
	('الوجبات الجاهزة', 2),
	('prepared meals', 2),
	('الخضروات والفواكه', 3),
	('fruit and vegetables', 3),
	('الالبان والبيض', 4),
	('dairy and eggs', 4),
	('اللحوم والاسماك', 5),
	('meat and fish', 5),
	('المخبوزات والحلويات', 6),
	('baked goods and sweets', 6),
	('المشروبات', 7),
	('drinks', 7),
	('الحبوب والبقول', 8),
	('grains and pulses', 8),
	('الصحة والعناية', 9),
	('health and care', 9),
	('الازياء والاكسسوارات', 10),
	('fashion and accessories', 10),
	('الالكترونيات', 11),
	('electronics', 11),
	('المنزل والمطبخ', 12),
	('home and kitchen', 12),
	('الكتب والقرطاسية', 13),
	('books and stationery', 13),
	('الالعاب والهوايات', 14),
	('toys and hobbies', 14),
	('الهدايا والديكور', 15),
	('gifts and decor', 15);

INSERT INTO finance.captain_pay_cutover (singleton, installed_at) VALUES
	(true, CURRENT_TIMESTAMP);

INSERT INTO fulfillment.vehicle_assignment_activation (id, active, revision, activated_by, activated_at) VALUES
	(1, false, 1, NULL, NULL);

INSERT INTO fulfillment.vehicle_service_policy_heads (service, version, updated_at) VALUES
	('store', 0, CURRENT_TIMESTAMP),
	('ride', 0, CURRENT_TIMESTAMP),
	('parcel', 0, CURRENT_TIMESTAMP),
	('shopping', 0, CURRENT_TIMESTAMP);

INSERT INTO logistics.parcel_policy_head (singleton, version) VALUES
	(true, NULL);

INSERT INTO merchants.discovery_categories (id, name_ar, destination, icon, sort_order, active, revision) OVERRIDING SYSTEM VALUE VALUES
	(11, 'الهدايا', 'stores', 'gift', 110, true, 1),
	(1, 'المطاعم', 'stores', 'restaurant', 10, true, 2),
	(2, 'البقالات والسوبر ماركت', 'stores', 'groceries', 20, true, 2),
	(3, 'الخضروات والفواكه', 'stores', 'produce', 30, true, 2),
	(4, 'المخابز والحلويات', 'stores', 'bakery', 40, true, 2),
	(5, 'الصيدليات', 'stores', 'pharmacy', 50, true, 2),
	(6, 'العطور والتجميل', 'stores', 'perfume', 60, true, 2),
	(7, 'الملابس والإكسسوارات', 'stores', 'clothing', 70, true, 2),
	(8, 'الإلكترونيات', 'stores', 'electronics', 80, true, 2),
	(9, 'المنزل والأدوات', 'stores', 'household', 90, true, 2),
	(10, 'الكتب والقرطاسية', 'stores', 'stationery', 100, true, 2),
	(12, 'وصل لي', 'parcels', 'parcel', 120, true, 2),
	(13, 'نقل الركاب', 'rides', 'ride', 130, true, 2),
	(14, 'الشراء من المواقع العالمية', 'shopping', 'shopping-bag', 140, true, 1);

INSERT INTO shopping.site_revisions (site_id, revision, publisher_id, origin, reason, name, domain, active, published_at) VALUES
	(1, 2, NULL, 'migration', 'unapproved_initial_site', 'شي إن', 'shein.com', false, CURRENT_TIMESTAMP),
	(2, 2, NULL, 'migration', 'unapproved_initial_site', 'علي بابا', 'alibaba.com', false, CURRENT_TIMESTAMP),
	(3, 2, NULL, 'migration', 'unapproved_initial_site', 'نون', 'noon.com', false, CURRENT_TIMESTAMP);

INSERT INTO shopping.sites (id, name, domain, active, revision, creation_key, created_by) OVERRIDING SYSTEM VALUE VALUES
	(1, 'شي إن', 'shein.com', false, 2, NULL, NULL),
	(2, 'علي بابا', 'alibaba.com', false, 2, NULL, NULL),
	(3, 'نون', 'noon.com', false, 2, NULL, NULL);

SELECT pg_catalog.setval('catalog.catalogue_proposals_id_seq', 1, false);

SELECT pg_catalog.setval('catalog.item_ids', 1, false);

SELECT pg_catalog.setval('catalog.private_sku_image_events_id_seq', 1, false);

SELECT pg_catalog.setval('catalog.product_categories_id_seq', 15, true);

SELECT pg_catalog.setval('catalog.product_category_events_id_seq', 1, false);

SELECT pg_catalog.setval('catalog.product_category_requests_id_seq', 1, false);

SELECT pg_catalog.setval('catalog.shared_catalogue_events_id_seq', 1, false);

SELECT pg_catalog.setval('catalog.shared_products_id_seq', 1, false);

SELECT pg_catalog.setval('catalog.shared_variants_id_seq', 1, false);

SELECT pg_catalog.setval('commerce.order_ids', 1, false);

SELECT pg_catalog.setval('commerce.order_messages_id_seq', 1, false);

SELECT pg_catalog.setval('content.banners_id_seq', 1, false);

SELECT pg_catalog.setval('developer.api_credentials_id_seq', 1, false);

SELECT pg_catalog.setval('developer.webhook_deliveries_id_seq', 1, false);

SELECT pg_catalog.setval('developer.webhook_endpoints_id_seq', 1, false);

SELECT pg_catalog.setval('discovery.store_reviews_id_seq', 1, false);

SELECT pg_catalog.setval('finance.account_ids', 1, false);

SELECT pg_catalog.setval('finance.entry_ids', 1, false);

SELECT pg_catalog.setval('finance.postings_id_seq', 1, false);

SELECT pg_catalog.setval('finance.synthetic_captain_pay_policies_version_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.assignment_documents_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.registered_vehicle_holds_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.registered_vehicles_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.shopping_group_events_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.shopping_groups_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.vehicle_assignment_reservations_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.vehicle_document_review_history_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.vehicle_fuel_reports_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.vehicle_inspection_reports_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.vehicle_registry_history_id_seq', 1, false);

SELECT pg_catalog.setval('fulfillment.vehicle_safety_holds_id_seq', 1, false);

SELECT pg_catalog.setval('geography.city_ids', 1, false);

SELECT pg_catalog.setval('geography.customer_address_ids', 1, false);

SELECT pg_catalog.setval('geography.service_area_ids', 1, false);

SELECT pg_catalog.setval('identity.person_id_seq', 9999, true);

SELECT pg_catalog.setval('inventory.branch_transfers_sequence_id_seq', 1, false);

SELECT pg_catalog.setval('inventory.movements_id_seq', 1, false);

SELECT pg_catalog.setval('logistics.parcel_policy_versions_version_seq', 1, false);

SELECT pg_catalog.setval('logistics.parcel_requests_id_seq', 1, false);

SELECT pg_catalog.setval('merchants.discovery_categories_id_seq', 14, true);

SELECT pg_catalog.setval('merchants.discovery_category_events_id_seq', 1, false);

SELECT pg_catalog.setval('merchants.merchant_id_seq', 999, true);

SELECT pg_catalog.setval('merchants.store_ids', 1, false);

SELECT pg_catalog.setval('mobility.rides_id_seq', 1, false);

SELECT pg_catalog.setval('notifications.order_push_queue_id_seq', 1, false);

SELECT pg_catalog.setval('promotions.campaigns_id_seq', 1, false);

SELECT pg_catalog.setval('promotions.coupons_id_seq', 1, false);

SELECT pg_catalog.setval('shopping.hub_receipts_id_seq', 1, false);

SELECT pg_catalog.setval('shopping.purchase_attempts_id_seq', 1, false);

SELECT pg_catalog.setval('shopping.quotes_id_seq', 1, false);

SELECT pg_catalog.setval('shopping.requests_id_seq', 1, false);

SELECT pg_catalog.setval('shopping.sites_id_seq', 3, true);

SELECT pg_catalog.setval('support.cases_id_seq', 1, false);

SELECT pg_catalog.setval('support.internal_notes_id_seq', 1, false);

SELECT pg_catalog.setval('support.messages_id_seq', 1, false);

SELECT pg_catalog.setval('support.notifications_id_seq', 1, false);
