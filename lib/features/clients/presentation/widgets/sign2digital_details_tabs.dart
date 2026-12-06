import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_strings.dart';

import '../../../../core/theme/app_colors.dart';

class Sign2DigitalDetailsTabs extends StatelessWidget {
  const Sign2DigitalDetailsTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    this.horizontalPadding = 11,
    this.expandToWidth = false,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final double horizontalPadding;
  final bool expandToWidth;

  @override
  Widget build(BuildContext context) {
    final tabs = List<Widget>.generate(labels.length, (index) {
          final active = selectedIndex == index;
          return InkWell(
            key: Key('details-tab-$index'),
            onTap: () => onSelected(index),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 13),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: active ? AppColors.primary : AppColors.lightBorder,
                    width: active ? 2 : 1,
                  ),
                ),
              ),
              child: Text(
                AppStrings.of(context).tr(labels[index]),
                textAlign: expandToWidth ? TextAlign.center : TextAlign.start,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  letterSpacing: -0.3,
                  fontWeight: FontWeight.w500,
                  color: active ? AppColors.primary : AppColors.placeholder,
                ),
              ),
            ),
          );
        });
    if (expandToWidth) {
      return Row(children: [for (final tab in tabs) Expanded(child: tab)]);
    }
    return SingleChildScrollView(scrollDirection: Axis.horizontal,
      child: Row(children: tabs));
  }
}
