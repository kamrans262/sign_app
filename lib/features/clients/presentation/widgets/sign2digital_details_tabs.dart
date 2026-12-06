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
    this.filledSelection = false,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final double horizontalPadding;
  final bool expandToWidth;
  final bool filledSelection;

  @override
  Widget build(BuildContext context) {
    if (filledSelection) {
      return Container(
        decoration: BoxDecoration(color: AppColors.white,
          border: Border.all(color: AppColors.lightBorder),
          borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.all(4),
        child: Row(children: [
          for (var index = 0; index < labels.length; index++)
            Expanded(child: Semantics(
              selected: index == selectedIndex, button: true,
              child: Material(
                color: index == selectedIndex ? AppColors.primary : AppColors.white,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  key: Key('details-tab-$index'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onSelected(index),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
                    child: Text(AppStrings.of(context).tr(labels[index]),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'Inter', fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: index == selectedIndex ? AppColors.white : AppColors.primary)),
                  ),
                ),
              ),
            )),
        ]),
      );
    }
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
