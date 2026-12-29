import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import '../../web_menu_backups/web_menu_backups_providers.dart';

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
/// time slot, and note) and immediately syncs the booking status live to Firebase
/// so customers scanning that table's QR see "Already Booked" right away.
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

  final controller = ref.read(webMenuBackupsControllerProvider.notifier);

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
      final (_, pushed) = await controller.setTablePreBookedLive(
        tableId: table.id,
        preBooked: false,
        actor: user,
      );
      if (!context.mounted) return true;
      PgToast.success(
        context,
        'Table ${table.code} is now Free',
        subtitle: pushed
            ? 'Updated live on Dawatos Web Menu'
            : 'Saved locally · Push changes when online',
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
    final (_, pushed) = await controller.setTablePreBookedLive(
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
      subtitle: pushed
          ? 'Live Web Menu now shows "Already Booked" for ${table.code}'
          : 'Saved locally · Push to Live Web once online',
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
}) async {
  final guestCtrl = TextEditingController(text: table.preBookedGuestName);
  final timeCtrl = TextEditingController(text: table.preBookedTime);
  final noteCtrl = TextEditingController(text: table.preBookedNote);

  final result = await showDialog<PreBookDialogInput>(
    context: context,
    builder: (ctx) {
      final tokens = ctx.pgTokens;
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
                'Pre-Book Table ${table.code}',
                style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Customers scanning Table ${table.code}\'s QR on your live hosted web menu will immediately see an "Already Booked" notice.',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  key: const Key('prebook_guest_field'),
                  controller: guestCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Guest Name (Optional, staff only)',
                    hintText: 'e.g., Rahul Sharma',
                    prefixIcon: Icon(LucideIcons.user, size: 16),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm + 2),
                TextField(
                  key: const Key('prebook_time_field'),
                  controller: timeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Reserved Time (Optional)',
                    hintText: 'e.g., 8:00 PM',
                    prefixIcon: Icon(LucideIcons.clock, size: 16),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm + 2),
                TextField(
                  key: const Key('prebook_note_field'),
                  controller: noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Booking Note (Optional)',
                    hintText: 'e.g., Window seat, birthday setup',
                    prefixIcon: Icon(LucideIcons.messageSquare, size: 16),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          PgButton(
            label: 'Cancel',
            variant: PgButtonVariant.outline,
            onPressed: () => Navigator.of(ctx).pop(null),
          ),
          PgButton(
            key: const Key('prebook_confirm_btn'),
            label: 'Mark Pre-Booked',
            icon: LucideIcons.calendarCheck,
            onPressed: () => Navigator.of(ctx).pop(
              PreBookDialogInput(
                guestName: guestCtrl.text.trim(),
                bookingTime: timeCtrl.text.trim(),
                note: noteCtrl.text.trim(),
              ),
            ),
          ),
        ],
      );
    },
  );

  guestCtrl.dispose();
  timeCtrl.dispose();
  noteCtrl.dispose();
  return result;
}
