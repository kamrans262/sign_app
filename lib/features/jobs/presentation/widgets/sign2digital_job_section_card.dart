import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dashboard_colors.dart';
import '../../../../core/widgets/sign2digital_outlined_container.dart';
import '../../domain/job_details_model.dart';

class Sign2DigitalJobSectionCard extends StatelessWidget {
  const Sign2DigitalJobSectionCard({
    super.key,
    required this.details,
    required this.onTap,
  });

  const Sign2DigitalJobSectionCard.reminders({super.key, required this.onTap})
      : details = null;

  final JobSectionDetails? details;
  final VoidCallback onTap;

  static String? _asset(JobSection section) => switch (section) {
    JobSection.quotes => 'assets/icons/jobs.svg',
    JobSection.addenda => 'assets/icons/doc_numbering.svg',
    JobSection.documents => 'assets/icons/description.svg',
    JobSection.notes => 'assets/icons/description.svg',
    JobSection.siteReports => 'assets/icons/description.svg',
    JobSection.invoices => 'assets/icons/doc_numbering.svg',
    _ => null,
  };

  static IconData _icon(JobSection section) => switch (section) {
    JobSection.photos => Icons.photo_outlined,
    JobSection.purchases => Icons.shopping_cart_outlined,
    JobSection.time => Icons.history_toggle_off_outlined,
    JobSection.deposits => Icons.savings_outlined,
    JobSection.acceptance => Icons.check_circle,
    _ => Icons.description_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final section = details?.section;
    final asset = section == null ? null : _asset(section);
    final label = section?.label ?? 'Reminders';
    final subtitle = details?.subtitle ?? 'Tap to view';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('job-section-${section?.name ?? 'reminders'}'),
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Semantics(
          button: true,
          label: '${AppStrings.of(context).tr(label)}: ${AppStrings.of(context).tr(subtitle)}',
          child: Sign2DigitalOutlinedContainer(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: DashboardColors.paleBlue,
                  ),
                  child: Center(
                    child: asset == null
                        ? Icon(
                            section == null ? Icons.notifications_active_outlined : _icon(section),
                            size: 22,
                            color: AppColors.primary,
                          )
                        : SvgPicture.asset(
                            asset,
                            width: 22,
                            height: 22,
                            colorFilter: const ColorFilter.mode(
                              AppColors.primary,
                              BlendMode.srcIn,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStrings.of(context).tr(label),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                          letterSpacing: -0.3,
                          color: AppColors.dark,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        AppStrings.of(context).tr(subtitle),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                          letterSpacing: -0.3,
                          color: AppColors.placeholder,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
