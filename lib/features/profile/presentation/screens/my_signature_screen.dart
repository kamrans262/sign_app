import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../../core/widgets/sign2digital_approved_confirmation.dart';
import '../../../quotes/presentation/widgets/sign2digital_signature_draw_canvas.dart';
import '../../data/document_preferences_repository.dart';

class MySignatureScreen extends StatefulWidget {
  const MySignatureScreen({super.key});
  @override
  State<MySignatureScreen> createState() => _MySignatureScreenState();
}

class _MySignatureScreenState extends State<MySignatureScreen> {
  final _repo = DocumentPreferencesRepository.shared;
  final _capture = GlobalKey();
  final _strokes = <List<Offset>>[];
  Uint8List? _saved;
  bool _busy = true, _failed = false, _drawing = false;
  @override
  void initState() { super.initState(); _load(); }

  void _notice(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(AppStrings.of(context).tr(message))));
  }

  Future<void> _load() async {
    setState(() { _busy = true; _failed = false; });
    try {
      final png = await _repo.signature();
      if (mounted) setState(() { _saved = png; _drawing = png == null; });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Offset _point(Offset p, Size size) => Offset(
    (p.dx / size.width).clamp(0.0, 1.0).toDouble(),
    (p.dy / size.height).clamp(0.0, 1.0).toDouble());

  Future<void> _save() async {
    if (_busy || !_strokes.any((s) => s.length > 2 ||
        (s.length > 1 && (s.first - s.last).distance > 0.003))) {
      _notice('Please draw a signature before confirming.'); return;
    }
    final boundary = _capture.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return;
    setState(() => _busy = true);
    try {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw StateError('Signature export failed');
      final result = await _repo.saveSignature(bytes.buffer.asUint8List());
      if (result == null) throw StateError('Signature was not saved');
      if (mounted) setState(() { _saved = result; _drawing = false; _strokes.clear(); });
    } catch (_) {
      _notice('Unable to save signature.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final ok = await showDialog<bool>(context: context, builder: (dialog) =>
      Sign2DigitalApprovedConfirmation(title: const LocalizedUiText('Delete Signature?'),
        content: const LocalizedUiText('Previously signed documents will not change.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const LocalizedUiText('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const LocalizedUiText('Delete')),
        ]));
    if (!mounted || ok != true) return;
    setState(() => _busy = true);
    try {
      await _repo.deleteSignature();
      if (mounted) setState(() { _saved = null; _drawing = true; _strokes.clear(); });
    } catch (_) {
      _notice('Unable to delete signature.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: AppColors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle: true, title: 'My Signature',
        onBack: () => Navigator.of(context).maybePop()),
      Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
        if (_busy) const Center(child: CircularProgressIndicator())
        else if (_failed) TextButton(onPressed: _load, child: const LocalizedUiText('Tap to retry.'))
        else ...[
          if (_saved != null) ...[
            const LocalizedUiText('Saved Signature'),
            const SizedBox(height: 15),
            Sign2DigitalSignatureDisplay(signaturePng: _saved),
            const SizedBox(height: 20),
          ],
          if (_drawing) ...[
            Container(height: 258, decoration: Sign2DigitalMutedPreviewStyle.decoration,
              child: Stack(children: [
                Positioned.fill(bottom: 55, child: Sign2DigitalSignatureDrawCanvas(
                  captureKey: _capture, strokes: _strokes,
                  onStart: (p, s) => setState(() => _strokes.add([_point(p,s)])),
                  onUpdate: (p, s) { if (_strokes.isNotEmpty) setState(() => _strokes.last.add(_point(p,s))); })),
                Sign2DigitalSignatureClearButton(onPressed: () => setState(_strokes.clear)),
              ])),
            const SizedBox(height: 20),
            Sign2DigitalPrimaryButton(label: 'Save Signature', onPressed: _save),
            if (_saved != null) TextButton(onPressed: () => setState(() { _drawing = false; _strokes.clear(); }),
              child: const LocalizedUiText('Cancel')),
          ] else ...[
            Sign2DigitalPrimaryButton(label: 'Replace Signature', onPressed: () => setState(() => _drawing = true)),
            TextButton(onPressed: _delete, child: const LocalizedUiText('Delete Signature')),
          ],
        ],
      ])),
    ])));
}
