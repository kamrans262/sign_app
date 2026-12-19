import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';

/// Compact, single-month calendar for the expense period selector.
class ExpenseDateRangeDialog extends StatefulWidget {
  const ExpenseDateRangeDialog({
    super.key,
    required this.firstDate,
    required this.lastDate,
    this.initialRange,
    this.initialMonth,
  });

  final DateTime firstDate, lastDate;
  final DateTimeRange? initialRange;
  final DateTime? initialMonth;

  @override
  State<ExpenseDateRangeDialog> createState() => _ExpenseDateRangeDialogState();
}

class _ExpenseDateRangeDialogState extends State<ExpenseDateRangeDialog> {
  late DateTime _month;
  DateTime? _start, _end;
  final _today = DateUtils.dateOnly(DateTime.now());

  @override
  void initState() {
    super.initState();
    _start = widget.initialRange?.start;
    _end = widget.initialRange?.end;
    var day = _start ?? widget.initialMonth ?? _today;
    if (day.isBefore(widget.firstDate)) day = widget.firstDate;
    if (day.isAfter(widget.lastDate)) day = widget.lastDate;
    _month = DateTime(day.year, day.month);
  }

  bool get _hasPrevious => _month.isAfter(
    DateTime(widget.firstDate.year, widget.firstDate.month));
  bool get _hasNext => _month.isBefore(
    DateTime(widget.lastDate.year, widget.lastDate.month));

  void _select(DateTime day) {
    setState(() {
      final start = _start;
      if (start == null || _end != null) {
        _start = day;
        _end = null;
      } else if (day.isBefore(start)) {
        _start = day;
        _end = start;
      } else {
        _end = day;
      }
    });
  }

  String _key(DateTime day) =>
    'expense-calendar-day-${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  Widget _dayCell(DateTime day, MaterialLocalizations localizations) {
    final enabled = !day.isBefore(widget.firstDate) && !day.isAfter(widget.lastDate);
    final endpoint = DateUtils.isSameDay(day, _start) ||
        DateUtils.isSameDay(day, _end);
    final inside = _start != null && _end != null &&
        !day.isBefore(_start!) && !day.isAfter(_end!);
    final today = DateUtils.isSameDay(day, _today);
    return Semantics(
      label: localizations.formatFullDate(day),
      selected: endpoint || inside,
      button: true,
      enabled: enabled,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Material(
          color: endpoint ? AppColors.primary :
              inside ? const Color(0xFFE3ECF0) : AppColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
            side: today && !endpoint
                ? const BorderSide(color: AppColors.primary)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey(_key(day)),
            onTap: enabled ? () => _select(day) : null,
            child: SizedBox(height: 39, child: Center(
              child: Text(localizations.formatDecimal(day.day),
                style: TextStyle(fontFamily: 'Inter', fontSize: 14,
                  fontWeight: endpoint ? FontWeight.w600 : FontWeight.w500,
                  color: endpoint ? AppColors.white :
                      enabled ? AppColors.dark : AppColors.placeholder)),
            )),
          ),
        ),
      ),
    );
  }

  Widget _dateField(String label, DateTime? date, MaterialLocalizations localizations) =>
    Expanded(child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F8FA),
        border: Border.all(color: AppColors.lightBorder),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LocalizedUiText(label, style: const TextStyle(fontFamily: 'Inter',
          color: AppColors.secondaryText, fontSize: 11)),
        const SizedBox(height: 4),
        Text(date == null ? '—' : localizations.formatCompactDate(date),
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontFamily: 'Inter', color: AppColors.dark,
            fontSize: 13, fontWeight: FontWeight.w600)),
      ]),
    ));

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final firstWeekday = localizations.firstDayOfWeekIndex;
    final offset = (_month.weekday % 7 - firstWeekday + 7) % 7;
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    final weeks = (offset + days + 6) ~/ 7;
    return Dialog(
      key: const Key('expense-calendar-dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      backgroundColor: AppColors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Icon(Icons.calendar_month_outlined, size: 22, color: AppColors.primary),
              const SizedBox(width: 9),
              const Expanded(child: LocalizedUiText('Select date range',
                style: TextStyle(fontFamily: 'Inter', fontSize: 17,
                  color: AppColors.dark, fontWeight: FontWeight.w600))),
              IconButton(
                key: const Key('expense-calendar-close'),
                tooltip: AppStrings.of(context).tr('Close'),
                icon: const Icon(Icons.close, color: AppColors.secondaryText),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              _dateField('Start Date', _start, localizations),
              const SizedBox(width: 8),
              _dateField('End Date', _end ?? _start, localizations),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              IconButton(
                key: const Key('expense-calendar-previous'),
                tooltip: localizations.previousMonthTooltip,
                onPressed: !_hasPrevious ? null : () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1)),
                icon: const Icon(Icons.chevron_left_rounded, color: AppColors.primary),
              ),
              Expanded(child: Text(localizations.formatMonthYear(_month),
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
                  fontWeight: FontWeight.w600, color: AppColors.dark))),
              IconButton(
                key: const Key('expense-calendar-next'),
                tooltip: localizations.nextMonthTooltip,
                onPressed: !_hasNext ? null : () => setState(
                  () => _month = DateTime(_month.year, _month.month + 1)),
                icon: const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
              ),
            ]),
            Row(children: [
              for (var i = 0; i < 7; i++)
                Expanded(child: Center(child: Text(
                  localizations.narrowWeekdays[(firstWeekday + i) % 7],
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 12,
                    color: AppColors.secondaryText, fontWeight: FontWeight.w500)))),
            ]),
            const SizedBox(height: 4),
            for (var week = 0; week < weeks; week++)
              Row(children: [
                for (var weekday = 0; weekday < 7; weekday++)
                  Expanded(child: Builder(builder: (_) {
                    final day = week * 7 + weekday - offset + 1;
                    return day < 1 || day > days
                        ? const SizedBox(height: 43)
                        : _dayCell(DateTime(_month.year, _month.month, day), localizations);
                  })),
              ]),
            const SizedBox(height: 12),
            Sign2DigitalPrimaryButton(
              key: const Key('expense-calendar-apply'),
              label: 'Apply', enabled: _start != null,
              onPressed: () {
                if (_start == null) return;
                Navigator.of(context).pop(DateTimeRange(
                  start: _start!, end: _end ?? _start!));
              },
            ),
          ]),
        ),
      ),
    );
  }
}
