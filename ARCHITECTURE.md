# ARCHITECTURE.md

## 1. نظرة عامة
Modular Monolith بخادم Dart (shelf) قابل للتوسع أفقياً (stateless) خلف Load Balancer، مع إمكانية فصل وحدات إلى خدمات لاحقاً دون تغيير العقود.

```
Flutter App (Android/iOS/Windows)
   │ REST (JSON, /v1)      │ WebSocket (events, tracking)
   ▼                       ▼
[ Reverse Proxy / TLS ] → [ Dart Server x N ]
                              ├─ PostgreSQL (primary + replica للقراءة)
                              ├─ Redis (cache, rate-limit, pub/sub, locks, presence)
                              ├─ S3-compatible storage (صور، فواتير، مستندات)
                              ├─ FCM / بدائل (Windows: WebSocket + إشعارات محلية)
                              └─ Google Maps APIs (Directions, Distance Matrix, Geocoding)
Worker (نفس الصورة بوضع worker): jobs، توزيع الطلبات، تسويات، تقارير، ضغط صور
```

## 2. وحدات الخادم
`auth`, `rbac`, `stores`, `catalog`, `pricing`, `cart`, `orders`, `dispatch`, `couriers`, `tracking`, `ledger`, `payroll`, `promotions`, `notifications`, `support` (شكاوى/تقييمات), `reports`, `media`, `audit`, `settings`, `sync`.
- كل وحدة: routes → service → repository. تواصل بين الوحدات عبر interfaces + أحداث داخلية (Outbox).
- **Outbox pattern**: الأحداث تُكتب في نفس معاملة DB ثم تُنشر عبر Redis Streams/WebSocket، لضمان عدم ضياعها.

## 3. قرارات معمارية رئيسية
| القرار | الاختيار | السبب |
|---|---|---|
| إدارة الحالة في Flutter | Riverpod | اختبار سهل، تقسيم لكل ميزة |
| التنقل | go_router مع guards حسب الصلاحية | واجهات ديناميكية |
| الشبكة | dio + interceptors (auth, idempotency, retry) | مزامنة |
| التخزين المحلي | drift (SQLite) | offline-first + طابور عمليات |
| Server framework | shelf + shelf_router | خفيف وقابل للتحكم |
| DB access | package `postgres` + طبقة repositories وSQL صريح | تحكم مالي دقيق |
| Migrations | ملفات SQL مرقّمة + runner خاص | قابل للتتبع |
| Realtime | WebSocket + Redis Pub/Sub بين النسخ | توسع أفقي |
| الأموال | `NUMERIC(18,4)` + عملة، لا double | سلامة مالية |

## 4. Offline & Sync (GEN-7, 07-12)
- الواجهة تكتب العمليات في outbox محلي مع `client_op_id` (UUID) ← تُرسل عند عودة الاتصال بـ`Idempotency-Key`.
- الخادم يرفض التكرار ويعيد النتيجة السابقة.
- مواقع الدلفري تُخزَّن محلياً بدفعات وتُرفع عند الاتصال؛ الخادم يرتّبها بالـtimestamp.
- حل التعارض: الخادم مرجع الحالة للطلبات والمال (server-wins)؛ الحقول غير المالية last-write-wins مع version.

## 5. دورة الطلب (State Machine)
`draft → submitted → offered → accepted → shopping → awaiting_customer_approval → purchased → out_for_delivery → delivered → closed`
فروع: `rejected/timeout → redistributed`, `cancelled (بضوابط)`, `partially_split`.
كل انتقال: تحقق صلاحية + تسجيل في `order_events` بالتوقيت + إشعار + (عند delivered/closed) قيود محاسبية داخل معاملة واحدة.

## 6. التوزيع (Dispatch)
نقاط: القرب (مسافة طرق مخزنة مؤقتاً) + عدد الطلبات الحالية + التوفر + منطقة العمل. عرض بمهلة قبول؛ انتهاء المهلة/الرفض ← الدلفري التالي؛ يدوي من الإدارة في أي وقت. الأوزان قابلة للضبط من الإعدادات.

## 7. المحاسبة
قيد مزدوج append-only: `journal_entries` + `journal_lines` (مدين = دائن لكل قيد، بقيد DB constraint/trigger). التصحيح بقيد عكسي فقط. إقفال الفترات يمنع الترحيل إليها. صندوق لكل دلفري = حساب في الدليل. تسعير/عمولات/أجور من جداول قواعد بإصدارات وتواريخ سريان.

## 8. التخزين والصور
رفع عبر presigned URL ← worker يضغط ويولّد مقاسات (thumb/medium/large، WebP) ← CDN-ready. فواتير المشتريات ومستندات الدلفري في bucket خاص بروابط موقّتة.

## 9. الإشعارات
FCM لـAndroid/iOS. Windows: قناة WebSocket + Windows toast، وWeb Push كخيار. تجريد `PushProvider` لإضافة بدائل. WhatsApp: رابط `wa.me` فقط للتواصل، دون API.

## 10. القابلية للتوسع
خوادم stateless، جلسات JWT قصيرة + refresh مخزن مجزّأ، Redis للـrate-limit والـlocks، فهارس جغرافية (PostGIS إن أمكن، وإلا geohash)، تقسيم جداول الأحداث/التتبع بالتاريخ، replica للتقارير، جداول تقارير مجمّعة.

## 11. البيئات والنشر
Docker multi-stage؛ `docker-compose` للتطوير (postgres, redis, minio, server, worker)؛ CI على GitHub Actions: analyze + tests + build؛ بيئات dev/test/prod بأسرار منفصلة (لا أسرار في المستودع).

## 12. المراقبة
سجلات JSON مع `request_id`، مقاييس Prometheus، تتبع أخطاء (Sentry أو مكافئ)، health/readiness endpoints.
