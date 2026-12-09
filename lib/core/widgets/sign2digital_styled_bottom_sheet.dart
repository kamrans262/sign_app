import 'dart:math' as math;
import 'package:flutter/material.dart' as material;

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/sign2digital_motion.dart';
import 'sign2digital_modal_guard.dart';

/// Maximum visible height, including the header and drag handle.
const double sign2DigitalBottomSheetHeightRatio = 0.45;

/// Keep existing fixed-content action menus scrollable while leaving lists,
/// forms with their own scroll views, and bounded flex layouts in control of
/// their own scrolling. Apply at the builder boundary (including pickers).
material.Widget sign2DigitalScrollableSheetContent(material.Widget content) {
  if (content is material.SafeArea) {
    return material.SafeArea(
      key: content.key,
      left: content.left, top: content.top, right: content.right,
      bottom: content.bottom, minimum: content.minimum,
      maintainBottomViewPadding: content.maintainBottomViewPadding,
      child: sign2DigitalScrollableSheetContent(content.child),
    );
  }
  if (content is material.Padding && content.child != null) {
    return material.Padding(
      key: content.key, padding: content.padding,
      child: sign2DigitalScrollableSheetContent(content.child!),
    );
  }
  if (content is material.ConstrainedBox && content.child != null) {
    return material.ConstrainedBox(
      key: content.key, constraints: content.constraints,
      child: sign2DigitalScrollableSheetContent(content.child!),
    );
  }
  if (content is material.SizedBox && content.child != null) {
    return material.SizedBox(
      key: content.key, width: content.width, height: content.height,
      child: sign2DigitalScrollableSheetContent(content.child!),
    );
  }
  if (content is material.StatefulBuilder) {
    return material.StatefulBuilder(
      key: content.key,
      builder: (context, setState) => sign2DigitalScrollableSheetContent(
        content.builder(context, setState),
      ),
    );
  }
  if (content is material.Column &&
      !content.children.any((child) => child is material.Flexible ||
          child is material.Spacer || child is material.ScrollView ||
          child is material.SingleChildScrollView ||
          child is material.LayoutBuilder)) {
    return material.SingleChildScrollView(
      primary: false,
      child: content,
    );
  }
  return content;
}

/// Shared modal surface for all app bottom sheets. The transparent route may
/// reserve keyboard space, but the visible white sheet never exceeds 45%.
/// Explicit form sheets may opt out of the default cap and grow only as
/// tall as their content, up to the available safe screen height.
/// A smaller caller-supplied constraint still takes precedence.
Future<T?> showSign2DigitalBottomSheet<T>({
  required material.BuildContext context,
  required material.WidgetBuilder builder,
  material.Color? backgroundColor,
  double? elevation,
  material.ShapeBorder? shape,
  material.Clip? clipBehavior,
  material.Color? barrierColor,
  bool isScrollControlled = false,
  bool allowExpandedHeight = false,
  double scrollControlDisabledMaxHeightRatio = sign2DigitalBottomSheetHeightRatio,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useSafeArea = false,
  material.RouteSettings? routeSettings,
  material.AnimationController? transitionAnimationController,
  material.Offset? anchorPoint,
  material.BoxConstraints? constraints,
  material.AnimationStyle? sheetAnimationStyle,
  bool? requestFocus,
}) {
  final appTheme = AppTheme.light;
  final handle = showDragHandle ?? true;
  final ratio = allowExpandedHeight ? 1.0 : math.min(sign2DigitalBottomSheetHeightRatio,
      isScrollControlled ? sign2DigitalBottomSheetHeightRatio
          : scrollControlDisabledMaxHeightRatio.clamp(0.0, 1.0).toDouble());
  return Sign2DigitalModalGuard.run<T>(
    context,
    () => material.showModalBottomSheet<T>(
      context: context,
      // The visible surface below enforces the cap in both route modes.
      isScrollControlled: true,
      useRootNavigator: useRootNavigator,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      useSafeArea: useSafeArea || allowExpandedHeight,
      routeSettings: routeSettings,
      transitionAnimationController: transitionAnimationController,
      anchorPoint: anchorPoint,
      constraints: constraints == null ? null : material.BoxConstraints(
        minWidth: constraints.minWidth, maxWidth: constraints.maxWidth),
      sheetAnimationStyle: sheetAnimationStyle ?? Sign2DigitalMotion.bottomSheet,
      requestFocus: requestFocus,
      backgroundColor: material.Colors.transparent,
      elevation: 0,
      barrierColor: const material.Color(0x66000000),
      clipBehavior: material.Clip.none,
      showDragHandle: false,
      builder: (routeContext) => material.LayoutBuilder(
        builder: (layoutContext, available) {
          final media = material.MediaQuery.of(layoutContext);
          final inset = math.min(media.viewInsets.bottom, available.maxHeight);
          final cap = math.max(0.0, math.min(media.size.height * ratio,
            math.min(available.maxHeight - inset,
              constraints?.maxHeight ?? double.infinity)));
          return material.Padding(
            padding: material.EdgeInsets.only(bottom: inset),
            child: material.ConstrainedBox(
              key: const material.Key('sign2digital-bottom-sheet-surface'),
              constraints: material.BoxConstraints(maxHeight: cap),
              child: material.Theme(
                data: appTheme.copyWith(
                  listTileTheme: appTheme.listTileTheme.copyWith(
                    selectedColor: AppColors.primary,
                    selectedTileColor: const material.Color(0xFFE3ECF0),
                    contentPadding: const material.EdgeInsets.symmetric(
                      horizontal: 16, vertical: 4),
                    shape: material.RoundedRectangleBorder(
                      borderRadius: material.BorderRadius.circular(10)),
                  ),
                ),
                child: material.Material(
                  color: AppColors.white,
                  elevation: 0,
                  shape: const material.RoundedRectangleBorder(
                    borderRadius: material.BorderRadius.vertical(
                      top: material.Radius.circular(20))),
                  clipBehavior: material.Clip.antiAlias,
                  child: material.MediaQuery.removeViewInsets(
                    context: layoutContext,
                    removeBottom: true,
                    child: cap <= 0
                        ? const material.SizedBox.shrink()
                        : material.Column(
                            mainAxisSize: material.MainAxisSize.min,
                            crossAxisAlignment: material.CrossAxisAlignment.stretch,
                            children: [
                              if (handle && cap >= 48)
                                material.SizedBox(
                                  height: 32,
                                  child: material.Center(
                                    child: material.Container(
                                      width: 36, height: 4,
                                      decoration: material.BoxDecoration(
                                        color: AppColors.placeholder,
                                        borderRadius: material.BorderRadius.circular(4)),
                                    ),
                                  ),
                                ),
                              material.Flexible(
                                child: material.Builder(
                                  builder: (contentContext) =>
                                      sign2DigitalScrollableSheetContent(
                                        builder(contentContext)),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
