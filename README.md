# Delivery Marketplace Enterprise

منصة دليفري وتجارة إلكترونية متعددة المحلات (لبنان). الطلب يصل مباشرة للدلفري الذي يشتري ويسلّم.

- المتطلبات: `PROJECT_REQUIREMENTS.md` · الخطة: `MASTER_PLAN.md` · المهام: `TASK_BACKLOG.md`
- القواعد: `AGENTS.md` · الأمان: `SECURITY_POLICY.md` · القبول: `ACCEPTANCE_CRITERIA.md`

## البنية
```
apps/client/            Flutter (Android, iOS, Windows)
packages/design_system/ Design tokens + مكوّنات Material 3
packages/core_models/   نماذج Dart مشتركة
server/                 Dart Server (modular)
infra/                  Docker وإعدادات التشغيل
tools/  docs/
```

## التشغيل المحلي
راجع `infra/README.md` بعد اكتمال T002.
