# DATABASE_DESIGN.md

## قواعد عامة
- PostgreSQL، المفاتيح `uuid` (v7 إن أمكن)، `created_at/updated_at timestamptz`, `deleted_at` للحذف المنطقي حيث يلزم.
- الأموال: `NUMERIC(18,4)` + `currency CHAR(3)` (USD/LBP). لا float.
- النصوص ثنائية اللغة: أعمدة `name_ar`, `name_en`.
- الجداول المالية والـaudit: append-only (triggers تمنع UPDATE/DELETE).
- كل migration مرقّم `NNNN_name.sql` مع down مكتوب أو سبب عدم إمكانه.

## المجموعات والجداول الرئيسية

### هوية وصلاحيات (M01, M14)
`users`, `user_profiles`, `roles`, `permissions` (resource, action), `role_permissions`, `user_roles`, `user_permission_overrides`, `devices`, `sessions`, `otp_codes` (hash, expiry, attempts), `login_attempts`, `audit_log` (append-only), `approvals` (طلبات موافقة على عمليات حساسة).

### محلات (M02)
`stores`, `store_branches` (lat/lng, ساعات, حالة, `is_registered_partner`), `store_categories`, `coverage_zones` (polygon), `branch_zone_map`, `unregistered_places` (محلات يدخلها الزبون/الدلفري).

### كتالوج (M03)
`categories` (شجرة), `products`, `product_images`, `product_barcodes`, `product_variants` (حجم/لون/نكهة), `branch_products` (سعر/توفر/ظهور لكل فرع), `price_history` (append-only), `product_substitutes`, `import_jobs`, `import_job_rows`.

### سلة وطلبات (M04, M05)
`addresses`, `favorites`, `carts`, `cart_items` (قد تشير لمنتج مسجل أو نص حر + صورة), `orders`, `order_stops` (محل/فرع لكل نقطة شراء), `order_items` (الطلب، المشترى فعلياً، السعر المتفق، السعر الفعلي), `order_item_changes` (فرق سعر/بديل + موافقة الزبون), `order_events` (كل المراحل مع التوقيت), `order_assignments` (دلفري/نقطة/حالة/مهلة), `order_receipts` (صور الفواتير), `delivery_otps`, `idempotency_keys`.

### دلفري وتتبع (M06, M07)
`couriers`, `courier_documents`, `vehicles`, `courier_work_zones`, `shifts`, `breaks`, `courier_availability`, `courier_locations` (مقسّم شهرياً), `routes`, `route_stops`, `route_deviation_alerts`, `courier_ratings_agg`.

### تسعير وأجور (M08)
`delivery_fee_rules` (نوع، منطقة، فترة، شروط، أولوية، تاريخ سريان), `store_agreements` (محل/فرع، عمولة % أو ثابتة، إعفاء توصيل، مدة), `store_subscriptions`, `product_margin_rules`, `exchange_rates` (تاريخية), `min_order_rules`, `courier_pay_plans` (نوع الأجر + معاملاته), `courier_pay_assignments` (دلفري ↔ خطة بتاريخ), `pay_adjustments` (مكافآت/حسومات/بدلات).

### محاسبة (M09)
`accounts` (شجرة ديناميكية، نوع، عملة), `journal_entries`, `journal_lines` (قيد: Σمدين=Σدائن), `cash_boxes` (مرتبطة بحساب), `courier_cash_ledger`, `advances`, `settlements`, `settlement_lines`, `fiscal_periods` (open/closed), `financial_approvals`, `store_statements`, `payroll_runs`, `payroll_lines`, `external_accounting_mappings`.
قيود DB: trigger يتحقق توازن القيد عند الإقفال، يمنع الترحيل لفترة مغلقة، يمنع تعديل/حذف قيد معتمد.

### عروض (M11)
`promotions`, `promotion_rules`, `promotion_targets`, `promotion_stacking_rules`, `coupons`, `coupon_redemptions`, `loyalty_accounts`, `loyalty_transactions`, `promotion_cost_bearer`.

### شكاوى وتقييمات (M12)
`reviews` (هدف: محل/منتج/دلفري/توصيل، مرتبطة بطلب مسلَّم فقط), `review_media`, `tickets`, `ticket_events`, `ticket_assignments`, `refunds`, `liability_allocations`.

### إشعارات وإعدادات وتقارير (M10, M13, M16)
`notifications`, `push_tokens`, `notification_prefs`, `settings` (قيم نظام بإصدارات), `feature_flags`, `report_snapshots`, `saved_report_views`, `dashboard_layouts`, `outbox_events`, `jobs`.

## الفهارس والأداء
- `orders(status, created_at)`, `order_assignments(courier_id, status)`, `branch_products(branch_id, product_id)`, GIN/trigram على أسماء ar/en للبحث، فهرس جغرافي للفروع والمواقع.
- تقسيم `courier_locations`, `order_events`, `audit_log` بالتاريخ.
- جداول تجميع للتقارير تُحدَّث بالـworker.

## النسخ الاحتياطي
نسخة كاملة يومية + WAL archiving (PITR)، اختبار استعادة دوري موثّق، تشفير النسخ.
