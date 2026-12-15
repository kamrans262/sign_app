// Sign2Digital — reusable, local-only image upload control.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../services/local_file_selection.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

class Sign2DigitalImageUpload extends StatefulWidget {
  const Sign2DigitalImageUpload({super.key, this.onChanged, this.initialFile,
    this.savedLogoBytes, this.hasSavedLogo = false, this.loadingSavedLogo = false});

  final ValueChanged<PlatformFile?>? onChanged;
  final PlatformFile? initialFile;
  final Uint8List? savedLogoBytes;
  final bool hasSavedLogo, loadingSavedLogo;

  @override
  State<Sign2DigitalImageUpload> createState() =>
      _Sign2DigitalImageUploadState();
}

class _Sign2DigitalImageUploadState extends State<Sign2DigitalImageUpload> {
  PlatformFile? _file;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _file = widget.initialFile;
  }

  @override
  void didUpdateWidget(covariant Sign2DigitalImageUpload oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFile != oldWidget.initialFile) {
      _file = widget.initialFile;
    }
  }

  Future<void> _pick() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final selected = await LocalFileSelection.choose(
        extensions: const ['png', 'jpg', 'jpeg', 'webp'],
        limitBytes: 5 * 1024 * 1024,
      );
      if (!mounted || selected == null) return;
      final normalized = await _normalizeLogo(selected);
      if (!mounted) return;
      setState(() => _file = normalized);
      widget.onChanged?.call(normalized);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to select this image.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Keep the existing private API's 2 MB storage limit. Decode new raster
  // logos on-device and preserve aspect ratio and transparency as a PNG.
  Future<PlatformFile> _normalizeLogo(PlatformFile file) async {
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      throw const FormatException('Unable to select this image.');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (descriptor.width <= 0 || descriptor.height <= 0 ||
            descriptor.width * descriptor.height > 40000000) {
          throw const FormatException('Unable to select this image.');
        }
        Future<Uint8List> encode(int maxDimension) async {
          final landscape = descriptor.width >= descriptor.height;
          final width = landscape && descriptor.width > maxDimension
              ? maxDimension : null;
          final height = !landscape && descriptor.height > maxDimension
              ? maxDimension : null;
          final codec = await descriptor.instantiateCodec(
            targetWidth: width, targetHeight: height);
          try {
            final frame = await codec.getNextFrame();
            try {
              final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
              if (data == null) throw const FormatException('Unable to select this image.');
              return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
            } finally { frame.image.dispose(); }
          } finally { codec.dispose(); }
        }
        var png = await encode(1200);
        if (png.length > LocalFileSelection.maxBytes) png = await encode(680);
        if (png.length > LocalFileSelection.maxBytes) {
          throw const FormatException('Unable to select this image.');
        }
        final dot = file.name.lastIndexOf('.');
        final stem = dot > 0 ? file.name.substring(0, dot) : file.name;
        return PlatformFile(name: '$stem.png', size: png.length, bytes: png);
      } finally { descriptor.dispose(); }
    } finally { buffer.dispose(); }
  }

  void _remove() {
    setState(() {
      _file = null;
      _error = null;
    });
    widget.onChanged?.call(null);
  }

  Widget _preview() {
    final data = _file?.bytes ?? widget.savedLogoBytes;
    if (data == null) {
      if (widget.hasSavedLogo) {
        return const Icon(Icons.broken_image_outlined, size: 30, color: AppColors.primary);
      }
      return SvgPicture.asset(
        'assets/icons/upload-fill.svg',
        height: 24,
        width: 24,
      );
    }
    if (_file?.extension?.toLowerCase() == 'svg') {
      return SvgPicture.memory(
        data,
        width: 48,
        height: 42,
        fit: BoxFit.contain,
      );
    }
    return Image.memory(
      data,
      key: const Key('company-logo-image'),
      width: 220,
      height: 90,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasLogo = _file != null || widget.hasSavedLogo;
    final loading = _loading || (_file == null && widget.loadingSavedLogo);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: AppStrings.of(context).tr('Upload your logo. PNG, JPG or WebP, maximum 5 megabytes'),
          child: InkWell(
            key: const Key('company-logo-upload'),
            onTap: _pick,
            borderRadius: BorderRadius.circular(10),
            child: CustomPaint(
              foregroundPainter: _DashedRoundedBorder(AppColors.lightBorder),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 120),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      loading
                          ? const SizedBox(
                              height: 24,
                              width: 24,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : _preview(),
                      const SizedBox(height: 10),
                      Text(
                        AppStrings.of(context).tr(loading ? 'Loading...' :
                          !hasLogo ? 'Upload your logo' :
                          _file?.bytes == null && widget.savedLogoBytes == null
                            ? 'Company logo unavailable' : 'Tap to replace logo'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.outlinedButton,
                      ),
                      if (!hasLogo) ...[
                        const SizedBox(height: 8),
                        Text(
                          AppStrings.of(context).tr('PNG, JPG or WebP (max 5MB)'),
                          textAlign: TextAlign.center,
                          style: AppTextStyles.footer,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_file != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _remove,
              child: Text(AppStrings.of(context).tr('Remove logo')),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              AppStrings.of(context).tr(_error!),
              style: const TextStyle(color: Colors.red, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

class _DashedRoundedBorder extends CustomPainter {
  const _DashedRoundedBorder(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final border = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)),
      );
    final brush = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (final metric in border.computeMetrics()) {
      for (double start = 0; start < metric.length; start += 10) {
        canvas.drawPath(
          metric.extractPath(
            start,
            (start + 5).clamp(0.0, metric.length).toDouble(),
          ),
          brush,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRoundedBorder oldDelegate) =>
      oldDelegate.color != color;
}
