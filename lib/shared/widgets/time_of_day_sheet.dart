import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/clock_time.dart';
import 'buttons/primary_button.dart';
import 'choice_pill.dart';

/// Picks a time of day in 15-minute steps, in the device's 12- or 24-hour
/// convention. Resolves to minutes after midnight, or `null` when
/// dismissed.
Future<int?> showTimeOfDaySheet(
  BuildContext context, {
  required int initialMinuteOfDay,
  String title = 'Reminder time',
}) => showModalBottomSheet<int>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  useRootNavigator: true,
  builder: (context) =>
      TimeOfDaySheet(initialMinuteOfDay: initialMinuteOfDay, title: title),
);

/// The content of [showTimeOfDaySheet]: hour, minute (00, 15, 30, 45) and,
/// on a 12-hour device, AM/PM, as accessible pills, with the chosen time
/// announced as it changes.
class TimeOfDaySheet extends StatefulWidget {
  const TimeOfDaySheet({
    super.key,
    required this.initialMinuteOfDay,
    this.title = 'Reminder time',
  });

  final int initialMinuteOfDay;
  final String title;

  static const List<int> minutes = [0, 15, 30, 45];

  @override
  State<TimeOfDaySheet> createState() => _TimeOfDaySheetState();
}

class _TimeOfDaySheetState extends State<TimeOfDaySheet> {
  late int _hour = (widget.initialMinuteOfDay ~/ 60).clamp(0, 23);
  late int _minute = _nearestStep(widget.initialMinuteOfDay % 60);

  static int _nearestStep(int minute) =>
      TimeOfDaySheet.minutes.lastWhere((step) => step <= minute);

  int get _value => _hour * 60 + _minute;

  @override
  Widget build(BuildContext context) {
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final isPm = _hour >= 12;
    final hours = use24
        ? [for (var h = 0; h < 24; h++) h]
        : [
            for (final h in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11])
              h + (isPm ? 12 : 0),
          ];
    final formatted = ClockTime.format(_value, use24HourFormat: use24);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          0,
          AppSpacing.screenHorizontal,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              header: true,
              child: Text(widget.title, style: AppTypography.sectionTitle),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                'Reminders at $formatted',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            ),
            if (!use24) ...[
              const SizedBox(height: AppSpacing.md),
              _Label('Morning or afternoon'),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  ChoicePill(
                    label: 'AM',
                    selected: !isPm,
                    onSelected: () => setState(() => _hour = _hour % 12),
                  ),
                  ChoicePill(
                    label: 'PM',
                    selected: isPm,
                    onSelected: () => setState(() => _hour = _hour % 12 + 12),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            _Label('Hour'),
            Wrap(
              spacing: AppSpacing.xs,
              children: [
                for (final hour in hours)
                  ChoicePill(
                    label: use24
                        ? hour.toString().padLeft(2, '0')
                        : '${ClockTime.hour12(hour)}',
                    selected: hour == _hour,
                    onSelected: () => setState(() => _hour = hour),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            _Label('Minute'),
            Wrap(
              spacing: AppSpacing.xs,
              children: [
                for (final minute in TimeOfDaySheet.minutes)
                  ChoicePill(
                    label: ':${minute.toString().padLeft(2, '0')}',
                    selected: minute == _minute,
                    onSelected: () => setState(() => _minute = minute),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            PrimaryButton(
              label: 'Set $formatted',
              onPressed: () => Navigator.of(context).pop(_value),
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
      child: Text(text.toUpperCase(), style: AppTypography.labelSmall),
    ),
  );
}
