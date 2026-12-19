import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import '../../../clients/data/remote_client_repository.dart';
import '../../../clients/domain/client_details_model.dart';
import 'sign2digital_quote_shadow_panel.dart';

/// Quote-style collapsible editor, shared by both financial document forms.
class Sign2DigitalDocumentTextPanel extends StatefulWidget {
  const Sign2DigitalDocumentTextPanel({super.key, required this.title,
    required this.value, required this.onChanged, required this.toggleKey,
    required this.inputKey, required this.hint, this.controller,
    this.extra, this.maxLength, this.initiallyExpanded = false});
  final String title, value, hint;
  final ValueChanged<String> onChanged;
  final Key toggleKey, inputKey;
  final TextEditingController? controller;
  final Widget? extra;
  final int? maxLength;
  final bool initiallyExpanded;

  @override
  State<Sign2DigitalDocumentTextPanel> createState() => _DocumentTextPanelState();
}

class _DocumentTextPanelState extends State<Sign2DigitalDocumentTextPanel> {
  late bool _expanded = widget.initiallyExpanded;
  void _toggle() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) => Sign2DigitalQuoteShadowPanel(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: InkWell(key: widget.toggleKey, onTap: _toggle,
          borderRadius: BorderRadius.circular(10),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: LocalizedUiText(widget.title, style: const TextStyle(fontFamily: 'Inter',
              fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.dark))))),
        const SizedBox(width: 4),
        IconButton(
          tooltip: AppStrings.of(context).tr(_expanded ? 'Collapse' : 'Expand'),
          onPressed: _toggle,
          icon: AnimatedRotation(turns: _expanded ? .5 : 0, duration: const Duration(milliseconds: 180),
            child: const Icon(Icons.keyboard_arrow_down_rounded, size: 24, color: AppColors.secondaryText)),
          visualDensity: VisualDensity.compact, padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
        ),
      ]),
      if (_expanded) Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextFormField(key: widget.inputKey, controller: widget.controller,
            initialValue: widget.controller == null ? widget.value : null,
            minLines: 3, maxLines: null, maxLength: widget.maxLength,
            onChanged: widget.onChanged,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.dark),
            decoration: InputDecoration(
              hintText: AppStrings.of(context).tr(widget.hint),
              border: const OutlineInputBorder(),
            )),
          if (widget.extra != null) widget.extra!,
        ]),
      ),
    ]),
  );
}

/// Only explicit selections enter the public document. Never autofill a note.
class Sign2DigitalSpecialInstructionsPanel extends StatefulWidget {
  const Sign2DigitalSpecialInstructionsPanel({super.key, required this.value,
    required this.onChanged, required this.keyPrefix, this.clientId, this.repository});
  final String value, keyPrefix;
  final String? clientId;
  final ValueChanged<String> onChanged;
  final RemoteClientRepository? repository;

  @override
  State<Sign2DigitalSpecialInstructionsPanel> createState() => _SpecialInstructionsPanelState();
}

class _SpecialInstructionsPanelState extends State<Sign2DigitalSpecialInstructionsPanel> {
  late final _controller = TextEditingController(text: widget.value);
  Future<List<ClientRelatedRecord>>? _notes;
  int? _notesCompany;

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  @override
  void didUpdateWidget(covariant Sign2DigitalSpecialInstructionsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) {
      _controller.value = TextEditingValue(text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length));
    }
    if (oldWidget.clientId != widget.clientId || oldWidget.repository != widget.repository) _loadNotes();
  }

  void _loadNotes() {
    final repository = widget.repository;
    final id = widget.clientId;
    _notesCompany = ActiveCompanySession.companyId;
    _notes = repository != null && id != null && ActiveCompanySession.canRead('clients')
      ? repository.listClientNotes(id) : null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _choose(List<ClientRelatedRecord> notes) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final clientId = widget.clientId;
    final company = ActiveCompanySession.companyId;
    if (_notesCompany != company || !ActiveCompanySession.canRead('clients')) return;
    final selected = await showSign2DigitalBottomSheet<ClientRelatedRecord>(
      context: context,
      builder: (sheet) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const LocalizedUiText('Select from client notes', style: TextStyle(fontSize: 16,
              fontWeight: FontWeight.w600, color: AppColors.dark)),
            const SizedBox(height: 6),
            const LocalizedUiText('Selected instructions will be visible to the customer.',
              style: TextStyle(fontSize: 13, color: AppColors.secondaryText)),
            const SizedBox(height: 8),
            Flexible(child: ListView.separated(shrinkWrap: true, itemCount: notes.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, index) => ListTile(
                title: Text(notes[index].description),
                onTap: () => Navigator.of(sheet).pop(notes[index]),
              ))),
          ]),
      )),
    );
    if (!mounted || selected == null || widget.clientId != clientId || company != ActiveCompanySession.companyId) return;
    final value = [_controller.text.trim(), selected.description.trim()]
      .where((text) => text.isNotEmpty).join('\n');
    if (value.length > 12000) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: LocalizedUiText('Instructions are too long.')));
      return;
    }
    _controller.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ClientRelatedRecord>>(
    future: _notes,
    builder: (context, snapshot) {
      final notes = snapshot.data ?? const [];
      final current = _notesCompany == ActiveCompanySession.companyId &&
          ActiveCompanySession.canRead('clients');
      Widget? extra;
      if (current && snapshot.hasError) {
        extra = Align(alignment: Alignment.centerLeft,
          child: TextButton(onPressed: () => setState(_loadNotes),
            child: const LocalizedUiText('Retry')));
      } else if (current && snapshot.connectionState == ConnectionState.done && notes.isNotEmpty) {
        extra = Align(alignment: Alignment.centerLeft, child: TextButton.icon(
          key: Key('${widget.keyPrefix}-select-client-notes'),
          onPressed: () => _choose(notes), icon: const Icon(Icons.note_add_outlined, size: 18),
          label: const LocalizedUiText('Select from client notes')));
      }
      return Sign2DigitalDocumentTextPanel(
        title: 'Special Instructions (optional)', value: widget.value,
        onChanged: widget.onChanged, controller: _controller, maxLength: 12000,
        hint: 'Instructions for the customer', toggleKey: Key('${widget.keyPrefix}-instructions-toggle'),
        inputKey: Key('${widget.keyPrefix}-instructions-edit'),
        initiallyExpanded: widget.value.trim().isNotEmpty, extra: extra,
      );
    },
  );
}
