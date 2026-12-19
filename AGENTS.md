# AGENTS.md — قواعد العمل للوكلاء والمطورين

## المبادئ
1. المرجع الوحيد للمتطلبات: `PROJECT_REQUIREMENTS.md`. ممنوع حذف أو اختصار أي بند معتمد.
2. ممنوع استبدال وظيفة حقيقية بوظيفة وهمية (mock) في الإنتاج. الـmocks مسموحة في الاختبارات فقط.
3. ممنوع إضافة 2FA. الدخول للزبون برقم الهاتف + OTP؛ بقية الأدوار بحسب `SECURITY_POLICY.md`.
4. لا يُعلن اكتمال أي مهمة قبل تشغيل اختباراتها فعلياً وإرفاق النتيجة في الـPR. لا يُدّعى تشغيل عمال أو اختبارات لم تُشغَّل.

## بنية المستودع (Monorepo)
```
apps/client/            Flutter (Android, iOS, Windows) — تطبيق واحد
packages/design_system/ Flutter package: Material 3 + Custom tokens
packages/core_models/   Dart: نماذج مشتركة بين العميل والخادم
server/                 Dart Server (shelf) — وحدات modular
  lib/modules/m01_auth ... m14_security
  lib/shared/           db, redis, storage, events, errors
  migrations/           SQL migrations مرقّمة
infra/                  docker-compose, Dockerfiles, CI, backup scripts
docs/                   الوثائق التشغيلية
tools/                  seed, load tests, scripts
```
كل وحدة خادم: `api/ domain/ data/ events/ tests/` ولا تستورد من وحدة أخرى إلا عبر `interfaces` المعلنة.

## الفروع والـPR
- `main` محمي. فرع لكل مهمة: `task/<ID>-<slug>`.
- PR واحد لكل مهمة، يذكر الـID، ويعرض معايير القبول المحقَّقة ونتائج الاختبارات.
- لا دمج بدون مراجعة وبدون CI أخضر.
- كل مهمة تعلن ملفاتها/مساراتها في وصف الـIssue لتجنب التعارض؛ مهمتان لا تلمسان المسار نفسه بالتوازي.
- لا تكرار وظائف: ابحث في `shared/` والوحدات قبل إنشاء جديد.

## الإبلاغ
- المتابعة عبر GitHub Issues وPull Requests فقط.
- عائق حقيقي → Issue بوسم `blocker` ثم متابعة المهام المستقلة.
- قرار جوهري غير محسوم → Issue بوسم `decision` ولا يوقف المهام المستقلة.
- التقارير قصيرة: ما أُنجز، ما اختُبر، العائق إن وُجد. ممنوع لوحات HTML للمتابعة، وممنوع تحديثات دورية، وممنوع إعادة قراءة ملفات دون حاجة.

## معايير الكود
- Dart: `dart analyze` و`dart format` بدون تحذيرات. Flutter: `flutter analyze` نظيف.
- كل نص واجهة عبر ARB (ar/en)، لا نصوص صلبة. كل لون/مسافة عبر design tokens.
- كل مبلغ مالي = `NUMERIC(18,4)` + رمز عملة؛ ممنوع double للأموال.
- كل عملية مالية أو إنشاء طلب تحمل `Idempotency-Key`.
- كل عملية حساسة تكتب في `audit_log`.
- كل قاعدة تسعير/عمولة/أجر تأتي من جداول إعدادات، لا من الكود.

## تعريف الإنجاز (DoD)
كود + اختبارات وحدة/تكامل + migration (إن لزم) + ARB ar/en + RTL/LTR + dark/light (للواجهات) + توثيق + CI أخضر + معايير القبول في `ACCEPTANCE_CRITERIA.md` محققة.
