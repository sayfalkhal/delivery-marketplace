# التشغيل المحلي

```
cp infra/.env.example infra/.env     # عدّل القيم
docker compose -f infra/docker-compose.yml --env-file infra/.env up --build
```

- الخادم: http://localhost:8080/health و`/ready`
- MinIO Console: http://localhost:9001
- الترحيلات: `docker compose -f infra/docker-compose.yml exec server /app/bin/migrate up`

كل المنافذ مربوطة بـ127.0.0.1 فقط.

> الحالة: تم التحقق من صحة `docker-compose.yml` فقط (`docker compose config`). لم تُشغَّل الحاويات ولم يُبنَ الـDockerfile بعد، لأن الخادم (T003/T004) غير مكتوب وبيئة الكتابة بلا Dart. اختبار AC-T002 يتم على جهاز/CI فيه Docker.
