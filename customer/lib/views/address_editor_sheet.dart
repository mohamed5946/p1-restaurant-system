import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';

/// Opens the Server-Authoritative Branch Switcher bottom sheet showing every branch
/// returned in [CustomerViewModel.branchCandidates] with distance, ETA, and eligibility reason.
Future<void> showManualBranchPickerSheet(
  BuildContext context,
  CustomerViewModel vm,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AnimatedBuilder(
        animation: vm,
        builder: (_, _) {
          final candidates = vm.branchCandidates;
          final isAuto = vm.manualBranchId == null;

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: FoodieColors.border,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'فرع التحضير وزمن التوصيل المتوقع',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                const Text(
                  'السيرفر يرشح أقرب فرع مفتوح ومؤهل تلقائيًا، ويمكنك اختيار فرع آخر يدويًا لتحديث المنيو المتاح فيه.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: FoodieColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),

                // Option 0: Automatic Server Routing
                GestureDetector(
                  key: const ValueKey<String>('branch_pick_auto'),
                  onTap: vm.loadingCatalog
                      ? null
                      : () async {
                          final nav = Navigator.of(ctx);
                          final ok = await vm.selectManualBranch(null);
                          if (ok && ctx.mounted) {
                            nav.pop();
                            if (context.mounted) {
                              showFoodieToast(
                                context,
                                title: 'تم تفعيل التوجيه التلقائي للأقرب',
                                subtitle: vm.selectedBranch?.nameAr,
                                icon: Icons.near_me_rounded,
                              );
                            }
                          }
                        },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: isAuto ? FoodieColors.softPurple : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isAuto
                            ? FoodieColors.royalPurple
                            : FoodieColors.border,
                        width: 1.6,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.auto_awesome_rounded,
                          color: FoodieColors.royalPurple,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'التوجيه التلقائي من السيرفر (موصى به)',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'يختار أقرب فرع مفتوح ومكتمل الأصناف وأقل ضغطًا',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: FoodieColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FoodieOptionRadio(selected: isAuto),
                      ],
                    ),
                  ),
                ),

                if (candidates.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: FoodieColors.bg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text(
                      'لم يتم إضافة فروع نشطة بعد من لوحة مدير المطعم.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: FoodieColors.textSecondary,
                      ),
                    ),
                  ),

                // Server candidate branches
                ...candidates.map((cand) {
                  final branch = cand.branch;
                  final selectedManual = vm.manualBranchId == branch.id;
                  return Opacity(
                    opacity: cand.eligible ? 1.0 : 0.58,
                    child: GestureDetector(
                      key: ValueKey<String>('branch_pick_${branch.id}'),
                      onTap: (!cand.eligible || vm.loadingCatalog)
                          ? () {
                              if (!cand.eligible && context.mounted) {
                                showFoodieToast(
                                  context,
                                  title: 'الفرع غير مؤهل حاليًا',
                                  subtitle: cand.ineligibilityReasonAr,
                                  icon: Icons.info_outline_rounded,
                                );
                              }
                            }
                          : () async {
                              final nav = Navigator.of(ctx);
                              final ok = await vm.selectManualBranch(branch.id);
                              if (ok && ctx.mounted) {
                                nav.pop();
                                if (context.mounted) {
                                  showFoodieToast(
                                    context,
                                    title: 'تم اختيار ${branch.nameAr}',
                                    subtitle: P1Formatters.toWesternDigits(
                                      'تم تحديث المنيو · التوصيل خلال ${vm.currentEtaMinutes} دقيقة',
                                    ),
                                    icon: Icons.storefront_rounded,
                                  );
                                }
                              }
                            },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: selectedManual
                              ? FoodieColors.softPurple
                              : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: selectedManual
                                ? FoodieColors.royalPurple
                                : FoodieColors.border,
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    branch.nameAr,
                                    softWrap: true,
                                    style: const TextStyle(
                                      fontSize: 13.8,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    P1Formatters.toWesternDigits(
                                      '${QadoraLayout.formatEtaAr(cand.etaMinutes)} · ${cand.distanceKm.toStringAsFixed(1)} كم · ${branch.addressAr}',
                                    ),
                                    softWrap: true,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: FoodieColors.textSecondary,
                                    ),
                                  ),
                                  if (!cand.eligible &&
                                      cand.ineligibilityReasonAr != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        cand.ineligibilityReasonAr!,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: FoodieColors.danger,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              children: [
                                FoodieOptionRadio(selected: selectedManual),
                                IconButton(
                                  key: ValueKey<String>(
                                      'branch_map_btn_${branch.id}'),
                                  tooltip: 'عرض موقع الفرع على الخريطة',
                                  icon: const Icon(
                                    Icons.map_rounded,
                                    color: FoodieColors.royalPurple,
                                  ),
                                  onPressed: () => showDialog<void>(
                                    context: context,
                                    builder: (dialogCtx) => Directionality(
                                      textDirection: TextDirection.rtl,
                                      child: AlertDialog(
                                        backgroundColor: Colors.white,
                                        content: SizedBox(
                                          width: 420,
                                          child: QadoraLocationMapView(
                                            point: GeoPoint(
                                              lat: branch.lat,
                                              lng: branch.lng,
                                            ),
                                            titleAr: branch.nameAr,
                                            subtitleAr: branch.addressAr,
                                          ),
                                        ),
                                        actions: [
                                          TextButton.icon(
                                            onPressed: () =>
                                                ExternalLauncher
                                                    .openGoogleMaps(
                                              lat: branch.lat,
                                              lng: branch.lng,
                                              fallbackAddressQuery:
                                                  branch.addressAr,
                                            ),
                                            icon: const Icon(
                                                Icons.directions_rounded),
                                            label: const Text(
                                                'فتح في خرائط جوجل'),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(dialogCtx),
                                            child: const Text('إغلاق'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// Opens Address Picker / Editor supporting GPS coordinates AND manual Area + Street + Landmark.
Future<void> showCustomerAddressEditorSheet(
  BuildContext context,
  CustomerViewModel vm, {
  CustomerDeliveryAddress? existing,
}) async {
  final labelCtrl = TextEditingController(text: existing?.label ?? 'البيت');
  final areaCtrl = TextEditingController(text: existing?.area ?? '');
  final streetCtrl = TextEditingController(text: existing?.street ?? '');
  final landmarkCtrl = TextEditingController(text: existing?.landmark ?? '');
  double? capturedLat = existing?.lat;
  double? capturedLng = existing?.lng;
  bool locating = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            14,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: FoodieColors.border,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  existing == null
                      ? 'تحديد عنوان التوصيل وتوجيه أقرب فرع'
                      : 'تعديل عنوان التوصيل',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: locating
                      ? null
                      : () async {
                          setSheet(() => locating = true);
                          try {
                            final enabled =
                                await Geolocator.isLocationServiceEnabled();
                            if (!enabled) {
                              if (context.mounted) {
                                showFoodieToast(
                                  context,
                                  title: 'خدمة الموقع مقفولة',
                                  subtitle:
                                      'اكتب المنطقة والشارع يدويًا وسيطابقها السيرفر بأقرب فرع',
                                  icon: Icons.location_off_rounded,
                                );
                              }
                              setSheet(() => locating = false);
                              return;
                            }
                            var perm = await Geolocator.checkPermission();
                            if (perm == LocationPermission.denied) {
                              perm = await Geolocator.requestPermission();
                            }
                            if (perm == LocationPermission.denied ||
                                perm == LocationPermission.deniedForever) {
                              if (context.mounted) {
                                showFoodieToast(
                                  context,
                                  title: 'تم رفض إذن الموقع',
                                  subtitle:
                                      'أدخل المنطقة والشارع يدويًا لتوجيه الفرع',
                                  icon: Icons.edit_location_alt_rounded,
                                );
                              }
                              setSheet(() => locating = false);
                              return;
                            }
                            final pos = await Geolocator.getCurrentPosition(
                              locationSettings: const LocationSettings(
                                accuracy: LocationAccuracy.high,
                                timeLimit: Duration(seconds: 8),
                              ),
                            );
                            capturedLat = pos.latitude;
                            capturedLng = pos.longitude;
                            try {
                              final marks = await placemarkFromCoordinates(
                                pos.latitude,
                                pos.longitude,
                              );
                              if (marks.isNotEmpty) {
                                final m = marks.first;
                                if ((m.subLocality ?? '').trim().isNotEmpty) {
                                  areaCtrl.text = m.subLocality!.trim();
                                } else if ((m.locality ?? '')
                                    .trim()
                                    .isNotEmpty) {
                                  areaCtrl.text = m.locality!.trim();
                                }
                                final st = [m.street, m.thoroughfare]
                                    .where(
                                      (s) => s != null && s.trim().isNotEmpty,
                                    )
                                    .join('، ');
                                if (st.isNotEmpty) {
                                  streetCtrl.text = st;
                                }
                              }
                            } catch (_) {}
                            if (streetCtrl.text.trim().isEmpty) {
                              streetCtrl.text = P1Formatters.toWesternDigits(
                                'موقع GPS مثبت (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})',
                              );
                            }
                          } catch (_) {
                            if (context.mounted) {
                              showFoodieToast(
                                context,
                                title: 'تعذر التقاط GPS',
                                subtitle: 'اكتب المنطقة والشارع يدويًا بالأسفل',
                                icon: Icons.location_off_rounded,
                              );
                            }
                          } finally {
                            if (ctx.mounted) {
                              setSheet(() => locating = false);
                            }
                          }
                        },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: FoodieColors.royalPurple,
                    side: const BorderSide(
                      color: FoodieColors.royalPurple,
                      width: 1.5,
                    ),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: locating
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: FoodieColors.royalPurple,
                          ),
                        )
                      : const Icon(Icons.my_location_rounded, size: 19),
                  label: Text(
                    locating
                        ? 'جارٍ تحديد موقعك...'
                        : 'تحديد موقعي الحالي بالـ GPS',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                if (capturedLat != null && capturedLng != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    P1Formatters.toWesternDigits(
                      'إحداثيات مثبتة: ${capturedLat!.toStringAsFixed(4)}, ${capturedLng!.toStringAsFixed(4)}',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: FoodieColors.royalPurple,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                QadoraMapPinPicker(
                  key: const ValueKey<String>('address_map_pin_picker'),
                  initialPoint: (capturedLat != null && capturedLng != null)
                      ? GeoPoint(lat: capturedLat!, lng: capturedLng!)
                      : null,
                  onLocateMe: () => QadoraGps.locate(),
                  onPinChanged: (point) {
                    // Manual pin anywhere (even a place you're not at now);
                    // saved with the address and snapshotted into orders.
                    capturedLat = point.lat;
                    capturedLng = point.lng;
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: labelCtrl,
                  decoration: InputDecoration(
                    labelText: 'اسم العنوان (البيت / الشغل)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: areaCtrl,
                  decoration: InputDecoration(
                    labelText: 'المنطقة / الحي',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: streetCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'الشارع ورقم العمارة والدور والشقة',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: landmarkCtrl,
                  decoration: InputDecoration(
                    labelText: 'علامة مميزة قريبة (اختياري)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    onPressed: () async {
                      if (streetCtrl.text.trim().length < 3) {
                        showFoodieToast(
                          context,
                          title: 'أدخل اسم الشارع والعنوان بالتفصيل',
                          icon: Icons.error_outline_rounded,
                        );
                        return;
                      }
                      final nav = Navigator.of(ctx);
                      await vm.saveAddress(
                        existingId: existing?.id,
                        label: labelCtrl.text,
                        area: areaCtrl.text,
                        street: streetCtrl.text,
                        landmark: landmarkCtrl.text,
                        lat: capturedLat,
                        lng: capturedLng,
                      );
                      if (ctx.mounted) {
                        nav.pop();
                      }
                      if (context.mounted) {
                        showFoodieToast(
                          context,
                          title: 'تم حفظ العنوان وتحديث أقرب فرع',
                          subtitle: vm.selectedBranch?.nameAr,
                          icon: Icons.location_on_rounded,
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: FoodieColors.gold,
                      foregroundColor: FoodieColors.goldInk,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'حفظ العنوان وتحديث الفرع',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  labelCtrl.dispose();
  areaCtrl.dispose();
  streetCtrl.dispose();
  landmarkCtrl.dispose();
}
