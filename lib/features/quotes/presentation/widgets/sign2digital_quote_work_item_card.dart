import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import '../../../../core/widgets/sign2digital_form_dialog.dart';
import '../../../jobs/presentation/widgets/sign2digital_photo_source_card.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/quote_review_models.dart';
import 'sign2digital_quote_item_field.dart';
import 'sign2digital_quote_shadow_panel.dart';

/// Content-sized editable work item. No fixed cell height, no clipped values.
class Sign2DigitalQuoteWorkItemCard extends StatefulWidget {
  const Sign2DigitalQuoteWorkItemCard({
    super.key, required this.item, required this.number,
    required this.currency, required this.onChanged,
    this.remainingPhotoCount = 12, this.remainingPhotoBytes = 1500000,
    this.showPhotoAttachments = true,
    this.onRemove,
  });
  final QuoteReviewWorkItem item;
  final int number;
  final String currency;
  final VoidCallback onChanged;
  final int remainingPhotoCount;
  final int remainingPhotoBytes;
  final bool showPhotoAttachments;
  final VoidCallback? onRemove;

  @override
  State<Sign2DigitalQuoteWorkItemCard> createState() => _Sign2DigitalQuoteWorkItemCardState();
}

class _Sign2DigitalQuoteWorkItemCardState extends State<Sign2DigitalQuoteWorkItemCard> {
  QuoteReviewWorkItem get item => widget.item;
  int get number => widget.number;
  String get currency => widget.currency;
  VoidCallback get onChanged => widget.onChanged;
  bool _picking = false;

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: LocalizedUiText(message)));
  }

  Future<void> _pickPhotos({required bool camera}) async {
    if (_picking) return;
    if (widget.remainingPhotoCount <= 0 || widget.remainingPhotoBytes <= 0) {
      _notice('A quotation supports up to 12 photos and 1.5 MB of images.');
      return;
    }
    final target = item;
    setState(() => _picking = true);
    try {
      final picker = ImagePicker();
      final List<XFile> files;
      if (camera) {
        final captured = await picker.pickImage(source: ImageSource.camera,
          maxWidth: 900, maxHeight: 900, imageQuality: 55);
        files = captured == null ? [] : [captured];
      } else {
        files = await picker.pickMultiImage(maxWidth: 900, maxHeight: 900, imageQuality: 55);
      }
      if (!mounted || !identical(item, target)) return;
      final added = <String>[];
      var bytesLeft = widget.remainingPhotoBytes;
      for (final file in files) {
        final bytes = await file.readAsBytes();
        if (!mounted || !identical(item, target)) return;
        final jpeg = bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255;
        final png = bytes.length >= 8 && bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71;
        if ((!jpeg && !png) || bytes.length > 256000) {
          _notice('Use JPEG or PNG photos under 250 KB.');
          continue;
        }
        if (added.length >= widget.remainingPhotoCount || bytes.length > bytesLeft) {
          _notice('A quotation supports up to 12 photos and 1.5 MB of images.');
          break;
        }
        added.add(base64Encode(bytes));
        bytesLeft -= bytes.length;
      }
      if (added.isNotEmpty && mounted && identical(item, target)) {
        target.photos.addAll(added);
        onChanged();
      }
    } catch (_) {
      _notice(camera ? 'Unable to open the camera. Check camera permission.' : 'Unable to select images. Please try again.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _previewPhoto(int index) async {
    final target = item;
    final remove = await showDialog<bool>(context: context, builder: (dialogContext) => Sign2DigitalFormDialog(
      title: const LocalizedUiText('Attached Photos'),
      content: InteractiveViewer(child: Image.memory(base64Decode(target.photos[index]), fit: BoxFit.contain)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(AppStrings.of(dialogContext).tr('Delete photo'))),
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(AppStrings.of(dialogContext).tr('Close'))),
      ],
    ));
    if (remove == true && mounted && identical(item, target) && index < target.photos.length) {
      target.photos.removeAt(index);
      onChanged();
    }
  }

  Widget _inputRow(List<Widget> children) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 270) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 15),
            children[i],
          ],
        ]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: children[i]),
        ],
      ]);
    },
  );

  @override
  Widget build(BuildContext context) {
    final invalidQuantity = item.validQuantity == null;
    final invalidPrice = item.priceMinor == null;
    return Column(
      key: ValueKey('quote-work-item-${item.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 50, height: 50,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle,
              color: AppColors.white,
              border: Border.all(color: AppColors.lightBorder)),
            child: Text('$number', style: const TextStyle(fontFamily: 'Inter',
              fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.primary))),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextFormField(
              key: ValueKey('quote-title-${item.id}'),
              initialValue: item.title, onChanged: (value) {
                item.title = value; onChanged();
              },
              maxLines: null,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 16,
                fontWeight: FontWeight.w600, letterSpacing: -0.3, color: AppColors.dark),
              decoration: InputDecoration(hintText: AppStrings.of(context).tr('Item title'),
                isDense: true, contentPadding: EdgeInsets.zero,
                border: InputBorder.none),
            ),
            if (item.title.trim().isEmpty)
              const LocalizedUiText('Title required', style: TextStyle(
                fontSize: 12, color: Color(0xFFE6A23C))),
            const SizedBox(height: 5),
            TextFormField(
              key: ValueKey('quote-description-${item.id}'),
              initialValue: item.description, onChanged: (value) {
                item.description = value; onChanged();
              },
              maxLines: null, minLines: 1,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 12,
                  fontWeight: FontWeight.w500, color: AppColors.placeholder),
              decoration: InputDecoration(hintText: AppStrings.of(context).tr('Description'),
                  isDense: true, contentPadding: EdgeInsets.zero,
                  border: InputBorder.none),
            ),
          ])),
          if (widget.onRemove != null)
            IconButton(
              key: ValueKey('quote-remove-item-${item.id}'),
              tooltip: AppStrings.of(context).tr('Delete'),
              onPressed: widget.onRemove,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
              icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.primary),
            ),
        ]),
        const SizedBox(height: 15),
        _inputRow([
          Sign2DigitalQuoteItemField(key: ValueKey('qty-${item.id}'),
            label: 'Quantity', value: item.quantity, numeric: true,
            leadingIcon: Icons.shopping_cart_outlined, missing: invalidQuantity,
            onChanged: (value) { item.quantity = value; onChanged(); }),
          if (item.dimensions != null)
            Sign2DigitalQuoteItemField(key: ValueKey('dims-${item.id}'),
              label: 'Dimensions', value: item.dimensions!,
              leadingIcon: Icons.open_in_full_outlined,
              missing: item.dimensions!.trim().isEmpty,
              onChanged: (value) { item.dimensions = value; onChanged(); })
          else
            Sign2DigitalQuoteItemField(key: ValueKey('price-${item.id}'),
              label: 'Unit Price', value: item.unitPrice, numeric: true,
              missing: invalidPrice,
              onChanged: (value) { item.unitPrice = value; onChanged(); }),
        ]),
        if (item.dimensions != null) ...[
          const SizedBox(height: 15),
          _inputRow([
            Sign2DigitalQuoteItemField(key: ValueKey('price-${item.id}'),
              label: 'Unit Price', value: item.unitPrice, numeric: true,
              missing: invalidPrice,
              onChanged: (value) { item.unitPrice = value; onChanged(); }),
            Sign2DigitalQuoteItemField(key: ValueKey('total-${item.id}-${item.totalMinor}'),
              label: 'Total', value: quoteMoney(item.totalMinor, currency),
              readOnly: true, missing: item.totalMinor == null,
              onChanged: (_) {}),
          ]),
        ],
        if (item.dimensions == null && item.id.startsWith('manual-'))
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: () { item.dimensions = ''; onChanged(); },
            icon: const Icon(Icons.add, size: 16),
            label: const LocalizedUiText('Add dimensions'),
          )),
        for (final entry in item.otherFields.entries) ...[
          const SizedBox(height: 15),
          Sign2DigitalQuoteItemField(
            key: ValueKey('extra-${item.id}-${entry.key}'),
            label: entry.key, value: entry.value,
            missing: entry.value.trim().isEmpty ||
                item.unresolvedOtherFields.contains(entry.key),
            onChanged: (value) {
              item.otherFields[entry.key] = value;
              if (value.trim().isNotEmpty) {
                item.unresolvedOtherFields.remove(entry.key);
              }
              onChanged();
            },
          ),
        ],
        if (widget.showPhotoAttachments) ...[
        if (item.photos.isNotEmpty) ...[
          const SizedBox(height: 15),
          for (var start = 0; start < item.photos.length; start += 3) ...[
            Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: start + i < item.photos.length
                  ? InkWell(onTap: () => _previewPhoto(start + i),
                    child: ClipRRect(borderRadius: BorderRadius.circular(10),
                      child: Image.memory(base64Decode(item.photos[start + i]), height: 80, fit: BoxFit.contain)))
                  : const SizedBox.shrink()),
              ],
            ]),
            const SizedBox(height: 10),
          ],
        ],
        const SizedBox(height: 15),
        // Reuse the approved Job Photos source containers in every work item.
        IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: Sign2DigitalPhotoSourceCard(
            key: ValueKey('quote-item-upload-${item.id}'),
            decoration: Sign2DigitalQuoteShadowPanel.decoration,
            title: 'Upload', description: 'Choose existing photos',
            iconAsset: 'assets/icons/cloud-upload-outlined.svg',
            enabled: !_picking, onTap: () => _pickPhotos(camera: false),
          )),
          const SizedBox(width: 16),
          Expanded(child: Sign2DigitalPhotoSourceCard(
            key: ValueKey('quote-item-camera-${item.id}'),
            decoration: Sign2DigitalQuoteShadowPanel.decoration,
            title: 'Camera', description: 'Take a photo',
            iconAsset: 'assets/icons/camera-outlined.svg',
            enabled: !_picking, onTap: () => _pickPhotos(camera: true),
          )),
        ])),
        ],
      ],
    );
  }
}
