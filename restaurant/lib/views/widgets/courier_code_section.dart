import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../../view_models/restaurant_view_model.dart';

/// «كود تسجيل الدليفري» section shared by branch operations and the
/// owner/branch account tab. Visibility is role-gated inside the card
/// (owner + branch staff only); branch staff are fixed to their branch.
class CourierCodeSection extends StatelessWidget {
  final RestaurantViewModel viewModel;

  const CourierCodeSection({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final vm = viewModel;
    if (!vm.canViewCourierRegistrationCode) {
      return const SizedBox.shrink();
    }
    return CourierRegistrationCodeCard(
      role: vm.currentUser?.role,
      branches: vm.branches,
      selectedBranchId: vm.courierCodeBranchId,
      userBranchId: vm.currentUser?.branchId,
      code: vm.courierRegistrationCode,
      isLoading: vm.isLoadingCourierCode,
      errorAr: vm.courierCodeErrorAr,
      onBranchSelected: vm.selectCourierCodeBranch,
      onRefresh: vm.refreshCourierRegistrationCode,
      onExpired: vm.refreshCourierRegistrationCodeIfExpired,
    );
  }
}
