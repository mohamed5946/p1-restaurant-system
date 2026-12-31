# خطة ومعمارية منظومة قدورة (Qadora Restaurant System)

## 1. الهوية والنطاق
- **اسم المطعم**: **قدورة** (`Qadora`) — بادئة أرقام الطلبات المولدة من السيرفر: `QD-`.
- **الأقسام الأساسية**: `كشري` (`koshary`)، `طواجن` (`tagine`)، `كريبات` (`crepe`)، `بيتزا` (`pizza`)، مع إمكانية إضافة أقسام جديدة (مثل `إضافات`، `مشروبات`، `حلويات`) من صفحة إدارة المنتجات.
- **الهوية اللونية**: البنفسجي الأساسي `#5E2299` والبنفسجي الداكن `#342F50` / `#231338`، مع الأصفر الذهبي `#FAAE09` والبرتقالي الذهبي `#EA9508` ونص داكن `#1F1230` فوق الذهبي لضمان التباين والقراءة، ومكان نظيف مخصص للشعار الرسمي (`QadoraBrandMark`).

## 2. تطبيق مبادئ SOLID
- **SRP (المسؤولية الواحدة)**: فصل التوجيه (`BranchRoutingService`)، التسعير الحتمي بالقروش وفحص قيود الاختيارات (`OrderPricingCalculator`)، آلة الحالات وتنقيح الحقول الحساسة (`OrderStateMachine`)، تخزين الوسائط (`HybridMediaStorageAdapter`)، بث الأحداث والإشعارات (`PushEventService`)، ضغط الصور قبل الرفع (`ProductImageService`)، والتشخيص المنقح (`DiagnosticsLogger`).
- **OCP & ISP & DIP**: يعتمد منطق السيرفر على `IDatabaseAdapter` و `IMediaStorageAdapter`، وتعتمد الـ ViewModels في البرامج الثلاثة على عقود مقسمة حسب الدور (`AuthGateway`, `CustomerCatalogAndOrderGateway`, `BranchOperationsGateway`, `OwnerAdminGateway`, `CourierOperationsGateway`, `RealtimeEventsGateway`).

## 3. رحلة الطلب وقواعد الأمان الحتمية
1. **المراحل الخمسة الأساسية**:
   `pending_acceptance` ← `preparing` ← `ready` ← `out_for_delivery` ← `delivered`.
2. **الإلغاء الذري قبل القبول (`cancelled`)**:
   متاح للعميل فقط في `pending_acceptance` عبر شرط `WHERE status = 'pending_acceptance'` يحسم سباق القبول/الإلغاء ذريًا على السيرفر ويسترجع الكوبون إن وجد.
3. **فشل التوصيل وإرجاع الطلب (`returning_to_branch` ← `returned_to_branch`)**:
   يسجل المندوب سببًا إلزاميًا، فيخفي السيرفر رقم العميل فورًا، ولا يضيف أي مبلغ لعهدة المندوب أو مبيعات COD، ويبقى المندوب مقفولًا على الطلب حتى يؤكد موظف الفرع استلام المرتجع.
4. **خصوصية البيانات الحساسة**:
   - `delivery_pin` (4 أرقام): يُرسل للعميل صاحب الطلب فقط، ويُحذف على السيرفر من استجابات المالك والفرع والمندوب وسجلات التدقيق.
   - `customer_phone`: يظهر للمندوب المسند إليه الطلب أثناء `out_for_delivery` فقط، ويُحجب قبل الاستلام (`ready`) وبعد التسليم أو الفشل أو الإلغاء.
5. **تثبيت رابط السيرفر وقت البناء**:
   `https://p1-restaurant-api.ma4670156.workers.dev` مضمّن كـ `defaultValue` ويمرر في بناء Android وWindows مع إفشال البناء إن كان الرابط فارغًا أو ناقصًا أو غير HTTPS، وحذف أي شاشة تعديل رابط من واجهة المستخدم.
