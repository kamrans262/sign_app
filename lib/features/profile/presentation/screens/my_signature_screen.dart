import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../../core/widgets/sign2digital_outlined_container.dart';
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
  List<SavedSignature> _signatures = const [];
  bool _busy = true, _failed = false, _opening = false;
  @override
  void initState() { super.initState(); _load(); }

  void _notice(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(AppStrings.of(context).tr(message))));
  }

  Future<void> _load() async {
    setState(() { _busy = true; _failed = false; });
    try {
      final rows = await _repo.signatures();
      if (mounted) setState(() => _signatures = rows);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    if (_busy || _opening || _failed) return;
    if (_signatures.length >= 10) { _notice('A maximum of 10 saved signatures is allowed.'); return; }
    _opening = true;
    try {
      final rows = await Sign2DigitalNavigation.open<List<SavedSignature>>(
        context, const _DrawSavedSignatureScreen());
      if (mounted && rows != null) setState(() => _signatures = rows);
    } finally { _opening = false; }
  }

  Future<void> _change(Future<List<SavedSignature>> Function() action) async {
    if (_busy || _opening) return;
    setState(() => _busy = true);
    try {
      final rows = await action();
      if (mounted) setState(() => _signatures = rows);
    } catch (_) {
      _notice('Unable to save this setting. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(SavedSignature signature) async {
    if (_busy || _opening) return;
    final ok = await showDialog<bool>(context: context, builder: (dialog) =>
      Sign2DigitalApprovedConfirmation(title: const LocalizedUiText('Delete Signature?'),
        content: const LocalizedUiText('Previously signed documents will not change.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const LocalizedUiText('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const LocalizedUiText('Delete')),
        ]));
    if (!mounted || ok != true) return;
    await _change(() => _repo.removeSignature(signature.id));
  }

  Widget _card(SavedSignature signature) => Sign2DigitalOutlinedContainer(
    key: ValueKey('saved-signature-${signature.id}'),
    padding: const EdgeInsets.all(12),
    child: Row(children: [
      Container(width: 96, height: 58,
        decoration: Sign2DigitalMutedPreviewStyle.decoration,
        padding: const EdgeInsets.all(6),
        child: Image.memory(signature.png, fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined))),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const LocalizedUiText('Signature', style: TextStyle(fontFamily: 'Inter',
          fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.dark)),
        const SizedBox(height: 4),
        if (signature.isDefault)
          const Row(children: [
            Icon(Icons.check, size: 16, color: AppColors.primary),
            SizedBox(width: 4),
            Expanded(child: LocalizedUiText('Default', style: TextStyle(fontFamily: 'Inter',
              fontSize: 13, color: AppColors.primary, fontWeight: FontWeight.w500))),
          ])
        else
          InkWell(onTap: _busy ? null : () => _change(() => _repo.makeDefault(signature.id)),
            child: const Padding(padding: EdgeInsets.symmetric(vertical: 5),
              child: LocalizedUiText('Set as default', style: TextStyle(fontFamily: 'Inter',
                fontSize: 13, color: AppColors.primary, fontWeight: FontWeight.w500)))),
      ])),
      IconButton(tooltip: AppStrings.of(context).tr('Delete Signature'),
        icon: const Icon(Icons.delete_outline, color: AppColors.secondaryText),
        onPressed: _busy ? null : () => _delete(signature)),
    ]));

  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: AppColors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle: true, title: 'Signatures',
        onBack: () => Navigator.of(context).maybePop(),
        trailing: SizedBox(width: 78, child: Sign2DigitalPrimaryButton(
          label: 'Add', height: 40, compactLabel: true, labelWeight: FontWeight.w600,
          enabled: !_busy && !_failed, onPressed: _add))),
      Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4), children: [
          if (_busy) const Center(child: CircularProgressIndicator())
          else if (_failed) TextButton(onPressed: _load, child: const LocalizedUiText('Tap to retry.'))
          else if (_signatures.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 30),
            child: LocalizedUiText('No saved signature.', textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Inter', color: AppColors.secondaryText)))
          else for (final signature in _signatures) ...[_card(signature), const SizedBox(height: 12)],
        ])))),
    ])));
}

class _DrawSavedSignatureScreen extends StatefulWidget {
  const _DrawSavedSignatureScreen();
  @override
  State<_DrawSavedSignatureScreen> createState() => _DrawSavedSignatureScreenState();
}

class _DrawSavedSignatureScreenState extends State<_DrawSavedSignatureScreen> {
  final _capture = GlobalKey();
  final _strokes = <List<Offset>>[];
  bool _busy = false;

  Offset _point(Offset p, Size size) => Offset(
    (p.dx / size.width).clamp(0.0, 1.0).toDouble(),
    (p.dy / size.height).clamp(0.0, 1.0).toDouble());

  void _notice(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(AppStrings.of(context).tr(message))));
  }

  Future<void> _save() async {
    if (_busy) return;
    if (!_strokes.any((s) => s.length > 2 ||
        (s.length > 1 && (s.first - s.last).distance > 0.003))) {
      _notice('Please draw a signature before confirming.'); return;
    }
    final boundary = _capture.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.attached) return;
    setState(() => _busy = true);
    try {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw StateError('Signature export failed');
      final rows = await DocumentPreferencesRepository.shared.addSignature(bytes.buffer.asUint8List());
      if (mounted) Navigator.of(context).pop(rows);
    } catch (_) {
      _notice('Unable to save signature.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: AppColors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle: true, title: 'Add Signature',
        onBack: () { if (!_busy) Navigator.of(context).maybePop(); }),
      Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
        Container(height: 258, decoration: Sign2DigitalMutedPreviewStyle.decoration,
          child: Stack(children: [
            Positioned.fill(bottom: 55, child: Sign2DigitalSignatureDrawCanvas(
              captureKey: _capture, strokes: _strokes,
              onStart: (p, s) { if (!_busy) setState(() => _strokes.add([_point(p,s)])); },
              onUpdate: (p, s) { if (!_busy && _strokes.isNotEmpty) setState(() => _strokes.last.add(_point(p,s))); })),
            Sign2DigitalSignatureClearButton(onPressed: () { if (!_busy) setState(_strokes.clear); }),
          ])),
        const SizedBox(height: 20),
        Sign2DigitalPrimaryButton(label: 'Save Signature', onPressed: _save,
          loading: _busy, labelWeight: FontWeight.w600),
      ])),
    ])));
}
