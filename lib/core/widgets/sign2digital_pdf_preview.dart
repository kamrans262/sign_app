import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../localization/localized_ui_text.dart';
import '../theme/app_colors.dart';

/// Shows the original PDF bytes, without changing the document or its actions.
/// The parent supplies a bounded, expanded area instead of a fixed-height box.
class Sign2DigitalPdfPreview extends StatefulWidget {
  const Sign2DigitalPdfPreview({super.key, required this.bytes, this.onRetry});

  final Uint8List bytes;
  final VoidCallback? onRetry;

  @override
  State<Sign2DigitalPdfPreview> createState() => _Sign2DigitalPdfPreviewState();
}

class _Sign2DigitalPdfPreviewState extends State<Sign2DigitalPdfPreview> {
  Future<Uint8List> _buildBytes(PdfPageFormat _) async => widget.bytes;

  @override
  Widget build(BuildContext context) => PdfPreview.builder(
    key: ObjectKey(widget.bytes),
    build: _buildBytes,
    allowPrinting: false,
    allowSharing: false,
    canChangeOrientation: false,
    canChangePageFormat: false,
    canDebug: false,
    useActions: false,
    scrollViewDecoration: const BoxDecoration(color: Colors.white),
    maxPageWidth: 900,
    onError: (_, _) => Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const LocalizedUiText('Unable to load the PDF preview.'),
        if (widget.onRetry != null)
          TextButton(onPressed: widget.onRetry, child: const LocalizedUiText('Retry')),
      ]),
    ),
    pagesBuilder: (_, pages) => Sign2DigitalPdfPageView(pages: List.of(pages)),
  );
}

/// One continuous document surface: pinch anywhere, pan through all pages,
/// and double-tap to toggle between fit-width and a readable zoom level.
class Sign2DigitalPdfPageView extends StatefulWidget {
  const Sign2DigitalPdfPageView({super.key, required this.pages});

  final List<PdfPreviewPageData> pages;

  @override
  State<Sign2DigitalPdfPageView> createState() => _Sign2DigitalPdfPageViewState();
}

class _Sign2DigitalPdfPageViewState extends State<Sign2DigitalPdfPageView> {
  final _transform = TransformationController();
  Offset? _tapPosition;
  static const _pageGap = 6.0;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _toggleZoom(Size viewport, double documentHeight) {
    final tap = _tapPosition ?? viewport.center(Offset.zero);
    final scene = _transform.toScene(tap);
    final scale = _transform.value.getMaxScaleOnAxis() > 1.05 ? 1.0 : 2.25;
    // Preserve the point the user is reading rather than jumping to page one.
    final x = (tap.dx - scene.dx * scale)
        .clamp(viewport.width - viewport.width * scale, 0.0).toDouble();
    final y = (tap.dy - scene.dy * scale)
        .clamp(math.min(0.0, viewport.height - documentHeight * scale), 0.0)
        .toDouble();
    _transform.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(x, y, 0);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = constraints.biggest;
      if (!viewport.isFinite || viewport.isEmpty) return const SizedBox.shrink();
      final width = math.min(900.0, viewport.width);
      final offsets = <double>[];
      final heights = <double>[];
      var height = 0.0;
      for (final page in widget.pages) {
        offsets.add(height);
        final pageHeight = page.width > 0 && page.height > 0
            ? width * page.height / page.width : width * 1.414;
        heights.add(pageHeight);
        height += pageHeight + _pageGap;
      }
      final documentHeight = math.max(viewport.height, height - _pageGap);

      return GestureDetector(
        key: const Key('pdf-preview-zoom-surface'),
        behavior: HitTestBehavior.opaque,
        onDoubleTapDown: (details) => _tapPosition = details.localPosition,
        onDoubleTap: () => _toggleZoom(viewport, documentHeight),
        child: InteractiveViewer.builder(
          transformationController: _transform,
          minScale: 1,
          maxScale: 4,
          boundaryMargin: EdgeInsets.zero,
          builder: (context, visible) {
            // Only decode page images near the viewport, even for long PDFs.
            final top = math.min(visible.point0.y, visible.point2.y) - 240;
            final bottom = math.max(visible.point0.y, visible.point2.y) + 240;
            return SizedBox(
              width: viewport.width,
              height: documentHeight,
              child: Stack(children: [
                for (var index = 0; index < widget.pages.length; index++)
                  if (offsets[index] <= bottom &&
                      offsets[index] + heights[index] + _pageGap >= top)
                    Positioned(
                      left: (viewport.width - width) / 2,
                      top: offsets[index],
                      width: width,
                      height: heights[index] +
                          (index == widget.pages.length - 1 ? 0 : _pageGap),
                      child: Column(children: [
                        SizedBox(
                          width: width, height: heights[index],
                          child: Image(
                            key: ValueKey('pdf-preview-page-$index'),
                            image: widget.pages[index].image,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                        if (index < widget.pages.length - 1)
                          const SizedBox(height: _pageGap,
                            child: ColoredBox(color: AppColors.lightBorder,
                              child: SizedBox.expand())),
                      ]),
                    ),
              ]),
            );
          },
        ),
      );
    },
  );
}
