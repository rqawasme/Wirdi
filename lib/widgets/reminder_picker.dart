import 'package:flutter/material.dart';

import '../domain/commitment.dart';
import '../reminders/reminder_scheduler.dart';
import '../theme/theme.dart';

/// The reminder: a switch, the time once there is one, and a line when the
/// phone or the Settings switch is going to keep it quiet.
///
/// Says nothing about what a reminder is for or what missing one means. It is
/// a time, on the days it says, and that is all the row claims.
///
/// Turning it on is what asks the phone for permission, here and in every
/// sheet that has one.
class ReminderPicker extends StatefulWidget {
  const ReminderPicker({
    super.key,
    required this.reminder,
    required this.days,
    required this.suggested,
    required this.reminders,
    required this.remindersEnabled,
    required this.onChanged,
  });

  final ReminderTime? reminder;

  /// The days it sounds on, in words: under the switch once it is on.
  final String days;

  /// Where the time picker starts when there is no time yet.
  final ReminderTime suggested;

  final ReminderScheduler reminders;

  /// The switch in Settings, which this mentions when it is off and leaves
  /// alone.
  final bool remindersEnabled;

  final ValueChanged<ReminderTime?> onChanged;

  @override
  State<ReminderPicker> createState() => _ReminderPickerState();
}

class _ReminderPickerState extends State<ReminderPicker> {
  /// The phone said no to notifications when the reminder was turned on.
  bool _refused = false;

  /// A permission prompt or a time picker is open. A second tap on the switch
  /// while either is up would open another on top of it.
  bool _asking = false;

  Future<void> _setReminder(bool on) async {
    if (!on) {
      setState(() => _refused = false);
      widget.onChanged(null);
      return;
    }
    if (_asking) return;
    _asking = true;
    try {
      final bool allowed = await widget.reminders.requestPermission();
      if (!mounted) return;
      setState(() => _refused = !allowed);
      // Left off rather than set anyway. A reminder the phone will not show
      // is a switch that says something is going to happen when it is not.
      if (allowed) await _pickTime();
    } finally {
      _asking = false;
    }
  }

  /// Turning the reminder on asks for the time straight away, starting from a
  /// sensible hour for the part of the day; cancelling leaves it off. Once it
  /// is on, the time row asks again from the time already set.
  Future<void> _pickTime() async {
    final ReminderTime from = widget.reminder ?? widget.suggested;
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: from.hour, minute: from.minute),
      helpText: 'Remind me at',
    );
    if (picked == null || !mounted) return;
    widget.onChanged(ReminderTime(picked.hour, picked.minute));
  }

  @override
  Widget build(BuildContext context) {
    final ReminderTime? reminder = widget.reminder;
    final ThemeData theme = Theme.of(context);
    final TextStyle? note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            WirdiMetrics.space4,
            WirdiMetrics.space5,
            WirdiMetrics.space4,
            0,
          ),
          child: Text('Reminder', style: theme.textTheme.labelLarge),
        ),
        SwitchListTile(
          title: const Text('Remind me'),
          subtitle: Text(reminder == null ? 'No reminder' : widget.days),
          value: reminder != null,
          onChanged: _setReminder,
        ),
        if (reminder case final ReminderTime time)
          ListTile(
            title: const Text('Time'),
            trailing: Text(
              formatReminderTime(context, time),
              style: theme.textTheme.bodyLarge,
            ),
            onTap: _pickTime,
          ),
        if (_refused)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: WirdiMetrics.space4,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Notifications are off for Wirdi in your phone\'s '
                    'settings.',
                    style: note,
                  ),
                ),
                TextButton(
                  onPressed: widget.reminders.openSystemSettings,
                  child: const Text('Open settings'),
                ),
              ],
            ),
          )
        else if (reminder != null && !widget.remindersEnabled)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: WirdiMetrics.space4,
            ),
            child: Text(
              'Reminders are off in Settings, so this one will not sound '
              'until they are on again.',
              style: note,
            ),
          ),
      ],
    );
  }
}

/// [time] the way the phone writes times: 6:30 AM, or 06:30.
String formatReminderTime(BuildContext context, ReminderTime time) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(hour: time.hour, minute: time.minute),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
