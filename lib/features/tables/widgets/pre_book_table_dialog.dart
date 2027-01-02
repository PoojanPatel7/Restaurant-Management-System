import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';

/// Result returned from [showPreBookTableDialog].
class PreBookDialogInput {
  const PreBookDialogInput({
    required this.guestName,
    required this.bookingTime,
    required this.note,
  });

  final String guestName;
  final String bookingTime;
  final String note;
}

/// Opens a clean dialog to mark [table] as Pre-Booked (with optional guest name,
/// time slot, and note) and syncs the booking status via Dawatos Cloud
/// (PostgreSQL + WebSocket) across Counter PC, waiter phones, and guest menus.
Future<bool> runToggleTablePreBookedFlow(
  BuildContext context,
  WidgetRef ref, {
  required TableModel table,
}) async {
  final user = ref.read(currentUserProvider);
  if (user == null ||
      !user.isActive ||
      (user.role != UserRole.admin &&
          user.role != UserRole.manager &&
          user.role != UserRole.waiter &&
          !user.permissions.canManageTables)) {
    PgToast.warning(
      context,
      'Only Admin, Manager, or Waiter staff can manage table pre-bookings.',
      dedupeKey: 'prebook_perm',
    );
    return false;
  }

  final repo = ref.read(appDataProvider.notifier);

  if (table.isPreBooked) {
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Release Pre-Booking for ${table.code}?',
      message:
          'Table ${table.code} will become Free again and guests scanning its QR on the live web menu will be able to browse and order normally.',
      confirmLabel: 'Release Table',
    );
    if (confirmed != true || !context.mounted) return false;
    try {
      await repo.setTablePreBooked(
        tableId: table.id,
        preBooked: false,
        actor: user,
      );
      if (!context.mounted) return true;
      PgToast.success(
        context,
        'Table ${table.code} is now Free',
        subtitle: repo.isCloudPaired
            ? 'Updated live across Dawatos POS & Web Menu'
            : 'Saved locally on this terminal',
        dedupeKey: 'prebook_cleared_${table.id}',
      );
      return true;
    } catch (e) {
      if (context.mounted) PgToast.error(context, e.toString());
      return false;
    }
  }

  if (table.status != TableStatus.free) {
    PgToast.warning(
      context,
      'Table ${table.code} has an active order. Settle or free it before pre-booking.',
      dedupeKey: 'prebook_busy_${table.id}',
    );
    return false;
  }

  final input = await showPreBookTableDialog(context, table: table);
  if (input == null || !context.mounted) return false;

  try {
    await repo.setTablePreBooked(
      tableId: table.id,
      preBooked: true,
      guestName: input.guestName,
      bookingTime: input.bookingTime,
      note: input.note,
      actor: user,
    );
    if (!context.mounted) return true;
    PgToast.success(
      context,
      'Table ${table.code} marked Pre-Booked',
      subtitle: repo.isCloudPaired
          ? 'Synced across Counter PC, waiter phones & Web Menu'
          : 'Saved locally on this terminal',
      dedupeKey: 'prebook_set_${table.id}',
    );
    return true;
  } catch (e) {
    if (context.mounted) PgToast.error(context, e.toString());
    return false;
  }
}

/// Modal input dialog capturing optional reservation metadata for a pre-booked table.
Future<PreBookDialogInput?> showPreBookTableDialog(
  BuildContext context, {
  required TableModel table,
}) {
  return showDialog<PreBookDialogInput>(
    context: context,
    builder: (ctx) => _PreBookTableDialog(table: table),
  );
}

class _PreBookTableDialog extends StatefulWidget {
  const _PreBookTableDialog({required this.table});

  final TableModel table;

  @override
  State<_PreBookTableDialog> createState() => _PreBookTableDialogState();
}

class _PreBookTableDialogState extends State<_PreBookTableDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _guestCtrl;
  late final TextEditingController _timeCtrl;
  late final TextEditingController _noteCtrl;

  @override
  void initState() {
    super.initState();
    _guestCtrl = TextEditingController(text: widget.table.preBookedGuestName);
    _timeCtrl = TextEditingController(text: widget.table.preBookedTime);
    _noteCtrl = TextEditingController(text: widget.table.preBookedNote);
  }

  @override
  void dispose() {
    _guestCtrl.dispose();
    _timeCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: const Color(0xFFAF52DE).withValues(alpha: 0.14),
              borderRadius: AppRadius.controlBorder,
            ),
            alignment: Alignment.center,
            child: const Icon(
              LucideIcons.calendarClock,
              size: 18,
              color: Color(0xFFAF52DE),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Pre-Book Table ${widget.table.code}',
              style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Customers scanning Table ${widget.table.code}\'s QR on your live hosted web menu will immediately see an "Already Booked" notice.',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('prebook_guest_field'),
                  controller: _guestCtrl,
                  maxLength: 120,
                  validator: (v) =>
                      PgValidators.personNameOptional(v, max: 120),
                  decoration: const InputDecoration(
                    labelText: 'Guest Name (Optional, staff only)',
                    hintText: 'e.g., Rahul Sharma',
                    prefixIcon: Icon(LucideIcons.user, size: 16),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm + 2),
                TextFormField(
                  key: const Key('prebook_time_field'),
                  controller: _timeCtrl,
                  maxLength: 64,
                  validator: (v) =>
                      PgValidators.maxLength(v, 64, label: 'Reserved time'),
                  decoration: const InputDecoration(
                    labelText: 'Reserved Time (Optional)',
                    hintText: 'e.g., 8:00 PM',
                    prefixIcon: Icon(LucideIcons.clock, size: 16),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: AppSpacing.sm + 2),
                TextFormField(
                  key: const Key('prebook_note_field'),
                  controller: _noteCtrl,
                  maxLines: 2,
                  maxLength: 300,
                  validator: (v) =>
                      PgValidators.notesOptional(v, max: 300),
                  decoration: const InputDecoration(
                    labelText: 'Booking Note (Optional)',
                    hintText: 'e.g., Window seat, birthday setup',
                    prefixIcon: Icon(LucideIcons.messageSquare, size: 16),
                    counterText: '',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        PgButton(
          label: 'Cancel',
          variant: PgButtonVariant.outline,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        PgButton(
          key: const Key('prebook_confirm_btn'),
          label: 'Mark Pre-Booked',
          icon: LucideIcons.calendarCheck,
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.of(context).pop(
              PreBookDialogInput(
                guestName: _guestCtrl.text.trim(),
                bookingTime: _timeCtrl.text.trim(),
                note: _noteCtrl.text.trim(),
              ),
            );
          },
        ),
      ],
    );
  }
}
