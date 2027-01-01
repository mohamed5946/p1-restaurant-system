import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../../theme/restaurant_theme.dart';
import '../../view_models/restaurant_view_model.dart';

/// Branch name + exact location editor: movable map pin on the restaurant,
/// GPS/current-location shortcut, address text. Owner edits any branch,
/// branch manager only their own (enforced again in the ViewModel/server).
Future<void> showBranchLocationEditorSheet(
  BuildContext context,
  RestaurantViewModel vm,
  BranchModel branch,
) async {
  final nameCtrl = TextEditingController(text: branch.nameAr);
  final addressCtrl = TextEditingController(text: branch.addressAr);
  GeoPoint pin = GeoPoint(lat: branch.lat, lng: branch.lng);
  bool saving = false;
  String? errorAr;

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
                      color: RestaurantBrand.cardBorder,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'اسم الفرع وموقعه على الخريطة',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                const Text(
                  'حط الدبوس على مكان المطعم بالظبط — العملاء هيشوفوا الموقع ده، والتوجيه وحساب مسافة التوصيل هيعتمدوا عليه.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: RestaurantBrand.mutedInk,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 12),
                QadoraMapPinPicker(
                  key: const ValueKey<String>('branch_map_pin_picker'),
                  initialPoint: pin,
                  pinLabelAr: 'حرّك الخريطة وحط الدبوس على المطعم بالظبط',
                  onLocateMe: () => QadoraGps.locate(),
                  onPinChanged: (point) => pin = point,
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey<String>('branch_name_input'),
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم الفرع'),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('branch_address_input'),
                  controller: addressCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'عنوان الفرع بالتفصيل'),
                ),
                if (errorAr != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    errorAr!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: RestaurantBrand.crimson,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    key: const ValueKey<String>('save_branch_location_btn'),
                    onPressed: saving
                        ? null
                        : () async {
                            if (nameCtrl.text.trim().length < 3 ||
                                addressCtrl.text.trim().length < 3) {
                              setSheet(() => errorAr =
                                  'اكتب اسم الفرع وعنوانه بالتفصيل الأول');
                              return;
                            }
                            if (!pin.isValid) {
                              setSheet(() => errorAr =
                                  'حط دبوس الفرع على الخريطة في مكان صحيح');
                              return;
                            }
                            setSheet(() {
                              saving = true;
                              errorAr = null;
                            });
                            final nav = Navigator.of(ctx);
                            final updated = await vm.updateBranchSettings(
                              branchId: branch.id,
                              nameAr: nameCtrl.text.trim(),
                              addressAr: addressCtrl.text.trim(),
                              lat: pin.lat,
                              lng: pin.lng,
                            );
                            if (!ctx.mounted) return;
                            if (updated != null) {
                              nav.pop();
                            } else {
                              setSheet(() {
                                saving = false;
                                errorAr = vm.bannerErrorAr ??
                                    'تعذر حفظ موقع الفرع — حاول تاني';
                              });
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.gold,
                      foregroundColor: RestaurantBrand.goldInk,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    icon: saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: RestaurantBrand.goldInk,
                            ),
                          )
                        : const Icon(Icons.save_rounded),
                    label: const Text(
                      'حفظ اسم الفرع وموقعه',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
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
  nameCtrl.dispose();
  addressCtrl.dispose();
}
