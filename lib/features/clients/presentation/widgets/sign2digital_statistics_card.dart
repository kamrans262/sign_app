import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dashboard_colors.dart';

class Sign2DigitalStatisticsCard extends StatelessWidget {
  const Sign2DigitalStatisticsCard({
    super.key,
    required this.count,
    required this.label,
    required this.fallbackIcon,
    this.iconAsset,
    this.onTap,
  });

  final int count;
  final String label;
  final IconData fallbackIcon;
  final String? iconAsset;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: AppColors.lightBorder),
        borderRadius: BorderRadius.circular(10),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxWidth < 175;
          final diameter = compact ? 39.0 : 50.0;
          return Row(
            children: [
              Container(
                width: diameter,
                height: diameter,
                decoration: const BoxDecoration(
                  color: DashboardColors.paleBlue,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: iconAsset != null
                      ? SvgPicture.asset(
                          iconAsset!,
                          width: 23,
                          height: 23,
                          colorFilter: const ColorFilter.mode(
                            AppColors.primary,
                            BlendMode.srcIn,
                          ),
                        )
                      : Icon(fallbackIcon, size: 23, color: AppColors.primary),
                ),
              ),
              SizedBox(width: compact ? 6 : 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$count',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w600,
                        fontSize: 18,
                        letterSpacing: -0.3,
                        color: AppColors.dark,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      AppStrings.of(context).tr(label),
                      softWrap: false,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                        color: AppColors.placeholder,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
          ),
        ),
      ),
    );
  }
}
