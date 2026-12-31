# دليل إعداد ونشر سيرفر قدورة (Cloudflare Workers + D1 + R2 الاختياري + FCM الاختياري)

> **تنبيه هام**: لا يُنفذ أي أمر نشر إنتاجي (`wrangler deploy`) أو ترحيل قاعدة إنتاج (`wrangler d1 migrations apply --remote`) إلا بعد موافقة صريحة من محمد.

---

## 1. الهجرات (D1 Migrations)
توجد في `server/migrations/`:
- `0001_init.sql`: الجداول الأساسية والفهارس.
- `0002_seed.sql`: أقسام قدورة الأساسية (`كشري`، `طواجن`، `كريبات`، `بيتزا`) بدون فروع وهمية أو منتجات مشويات تجريبية أو أي كوبونات/عروض مخترعة؛ العروض الحقيقية تُدخل بعد اعتماد المالك فقط.
- `0003_qadora_production_upgrade.sql`:
  - توسيع حالات الطلب لتشمل `returning_to_branch` و `returned_to_branch` وحقول `delivery_landmark` وأسباب الإلغاء/الفشل وتأكيد المرتجع.
  - إضافة `image_url_snapshot` و `item_note` لجدول `order_items` لحماية لقطة الطلبات السابقة.
  - إضافة `ingredients_ar` و `sort_order` لجدول `menu_items` وجدول `branch_choice_overrides` لإتاحة الإضافات حسب الفرع.
  - إضافة `verified_until` لتوثيق الـ 6 أرقام المفروض من السيرفر للعمليات الحساسة.
  - إضافة جداول `media_assets`، `push_device_tokens`، و `realtime_events` وتنظيف أي أصناف تجريبية قديمة.

عند الموافقة على الترحيل السحابي:
```bash
cd server
npx wrangler d1 migrations apply p1-restaurant-db --remote
```

---

## 2. متغيرات الإنتاج والأسرار في `server/wrangler.jsonc`

### أ) متغيرات البيئة غير السرية (`vars`)
- `ENVIRONMENT`: `"production"`
- `DEMO_OTP_HINT`: `"false"` (مغلق تمامًا في الإنتاج لمنع كشف أكواد OTP في الاستجابة)
- `ALLOW_DEMO_SEED`: `"false"` (يمنع إعادة زرع أي حسابات تجريبية في الإنتاج)
- `ENFORCE_SENSITIVE_OTP`: `"true"` (يفرض توثيق 6 أرقام من السيرفر للعمليات الحساسة)

### ب) الأسرار عبر `wrangler secret put`
- `JWT_SECRET` **(إلزامي)**: مفتاح توقيع التوكنات `HMAC-SHA256` (32 حرفًا عشوائيًا على الأقل).
- `OWNER_BOOTSTRAP_SECRET` *(اختياري لإنشاء أول حساب مالك آمن على قاعدة نظيفة عبر `/api/v1/auth/bootstrap-owner`)*.
- `FCM_PROJECT_ID` و `FCM_ACCESS_TOKEN` *(الكود الحالي يقرأ هذين الاسمين فقط؛ تفعيل إشعارات الخلفية ما زال يحتاج إعداد Firebase داخل التطبيقات وتسجيل FCM token وتجديد access token، فلا يُعد Push الخلفي مكتملًا بعد)*.

### ج) ربط تخزين الصور Cloudflare R2 *(اختياري ومجهز في الكود)*
يعمل السيرفر تلقائيًا عبر `HybridMediaStorageAdapter`:
- إذا تم تفعيل R2 Bucket وربطه باسم `MEDIA_BUCKET` في `server/wrangler.jsonc`، تُخزن الصور المضغوطة (`WebP`) في R2 مباشرة وتُقدم مع ترويسات `ETag` و `Cache-Control`.
- قبل إنشاء R2 Bucket، يعمل التخزين تلقائيًا داخل جدول `media_assets` في D1 دون توقف رفع صور المنتجات.

---

## 3. رابط السيرفر داخل البرامج الثلاثة
الرابط الكامل مضمّن من وقت البناء داخل `customer` و `restaurant` و `courier`:
```text
https://p1-restaurant-api.ma4670156.workers.dev
```
لا يحتاج المستخدم لإدخال أي رابط يدويًا بعد التثبيت؛ ولتخصيص رابط عميل مستقبلي وقت البناء فقط يُمرر:
```bash
--dart-define=P1_API_URL=https://custom-api.example.com
```
