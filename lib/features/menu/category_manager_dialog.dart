import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';

/// Dialog for creating, renaming, toggling, reordering, and deleting menu categories.
class CategoryManagerDialog extends ConsumerStatefulWidget {
  const CategoryManagerDialog({super.key});

  /// Opens the category manager modal dialog.
  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const CategoryManagerDialog(),
    );
  }

  @override
  ConsumerState<CategoryManagerDialog> createState() =>
      _CategoryManagerDialogState();
}

class _CategoryManagerDialogState extends ConsumerState<CategoryManagerDialog> {
  static const Uuid _uuid = Uuid();

  final TextEditingController _newNameCtrl = TextEditingController();
  String? _newNameError;
  String? _editingCategoryId;
  final TextEditingController _editNameCtrl = TextEditingController();
  String? _editNameError;
  bool _isBusy = false;

  @override
  void dispose() {
    _newNameCtrl.dispose();
    _editNameCtrl.dispose();
    super.dispose();
  }

  List<MenuCategory> _sorted(List<MenuCategory> categories) {
    final copy = List<MenuCategory>.from(categories);
    copy.sort((a, b) {
      final order = a.sortOrder.compareTo(b.sortOrder);
      return order != 0 ? order : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return copy;
  }

  bool _canEditMenu() {
    final user = ref.read(currentUserProvider);
    return user != null &&
        user.isActive &&
        (user.role == UserRole.admin || user.permissions.canEditMenu);
  }

  Future<void> _addCategory(List<MenuCategory> existing) async {
    if (!_canEditMenu()) return;
    final name = _newNameCtrl.text.trim();
    final err = PgValidators.required(name, label: 'Category name');
    if (err != null) {
      setState(() => _newNameError = err);
      return;
    }
    final duplicate = existing.any(
      (c) => c.name.trim().toLowerCase() == name.toLowerCase(),
    );
    if (duplicate) {
      setState(() => _newNameError = 'A category with this name already exists');
      return;
    }

    setState(() {
      _isBusy = true;
      _newNameError = null;
    });
    try {
      final maxOrder = existing.fold<int>(
        0,
        (max, c) => c.sortOrder > max ? c.sortOrder : max,
      );
      final category = MenuCategory(
        id: 'cat-${_uuid.v4().substring(0, 8)}',
        name: name,
        sortOrder: maxOrder + 1,
        isActive: true,
      );
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertCategory(category);
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'CATEGORY_CREATED',
          message: 'Created menu category "${category.name}".',
          metadata: {'categoryId': category.id},
        );
      }
      _newNameCtrl.clear();
    } on LanMutationException catch (e) {
      if (mounted) setState(() => _newNameError = e.message);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _startEdit(MenuCategory category) {
    setState(() {
      _editingCategoryId = category.id;
      _editNameCtrl.text = category.name;
      _editNameError = null;
    });
  }

  void _cancelEdit() {
    setState(() {
      _editingCategoryId = null;
      _editNameError = null;
    });
  }

  Future<void> _saveEdit(
    MenuCategory category,
    List<MenuCategory> existing,
  ) async {
    if (!_canEditMenu()) return;
    final name = _editNameCtrl.text.trim();
    final err = PgValidators.required(name, label: 'Category name');
    if (err != null) {
      setState(() => _editNameError = err);
      return;
    }
    final duplicate = existing.any(
      (c) => c.id != category.id && c.name.trim().toLowerCase() == name.toLowerCase(),
    );
    if (duplicate) {
      setState(() => _editNameError = 'Duplicate category name');
      return;
    }

    setState(() {
      _isBusy = true;
      _editNameError = null;
    });
    try {
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertCategory(category.copyWith(name: name));
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'CATEGORY_UPDATED',
          message: 'Renamed menu category "${category.name}" to "$name".',
          metadata: {'categoryId': category.id},
        );
      }
      if (mounted) setState(() => _editingCategoryId = null);
    } on LanMutationException catch (e) {
      if (mounted) setState(() => _editNameError = e.message);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _toggleActive(MenuCategory category, bool isActive) async {
    if (!_canEditMenu()) return;
    setState(() => _isBusy = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertCategory(category.copyWith(isActive: isActive));
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'CATEGORY_TOGGLED',
          message:
              'Set category "${category.name}" ${isActive ? "active" : "hidden"}.',
          metadata: {'categoryId': category.id, 'isActive': isActive},
        );
      }
    } on LanMutationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _moveCategory(
    List<MenuCategory> sorted,
    int fromIndex,
    int toIndex,
  ) async {
    if (!_canEditMenu()) return;
    if (toIndex < 0 || toIndex >= sorted.length) return;
    setState(() => _isBusy = true);
    try {
      final reordered = List<MenuCategory>.from(sorted);
      final moved = reordered.removeAt(fromIndex);
      reordered.insert(toIndex, moved);
      final repo = ref.read(appDataProvider.notifier);
      for (var i = 0; i < reordered.length; i++) {
        final desiredOrder = i + 1;
        if (reordered[i].sortOrder != desiredOrder) {
          await repo.upsertCategory(reordered[i].copyWith(sortOrder: desiredOrder));
        }
      }
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'CATEGORY_REORDERED',
          message: 'Reordered category "${moved.name}" to position ${toIndex + 1}.',
          metadata: {'categoryId': moved.id, 'sortOrder': toIndex + 1},
        );
      }
    } on LanMutationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _deleteCategory(
    MenuCategory category,
    List<MenuCategory> allCategories,
    List<MenuItem> allItems,
  ) async {
    if (!_canEditMenu()) return;
    final linkedItems = allItems
        .where((i) => i.categoryId == category.id)
        .toList();
    final otherCategories = allCategories
        .where((c) => c.id != category.id)
        .toList();

    if (linkedItems.isNotEmpty) {
      if (otherCategories.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cannot delete "${category.name}" while ${linkedItems.length} item(s) belong to it. Create another category first.',
            ),
          ),
        );
        return;
      }

      final targetId = await showDialog<String>(
        context: context,
        builder: (_) => _ReassignDeleteDialog(
          category: category,
          linkedItemCount: linkedItems.length,
          targetCategories: otherCategories,
        ),
      );
      if (targetId == null || !mounted) return;

      setState(() => _isBusy = true);
      try {
        final repo = ref.read(appDataProvider.notifier);
        final targetCat = otherCategories.firstWhere((c) => c.id == targetId);
        for (final item in linkedItems) {
          await repo.upsertMenuItem(item.copyWith(categoryId: targetId));
        }
        await repo.deleteCategory(category.id);
        if (!repo.isClientMode) {
          await repo.logEvent(
            category: AuditCategory.menu,
            severity: AuditSeverity.warning,
            action: 'CATEGORY_DELETED',
            message:
                'Deleted category "${category.name}" and reassigned ${linkedItems.length} item(s) to "${targetCat.name}".',
            metadata: {
              'deletedCategoryId': category.id,
              'reassignedToCategoryId': targetId,
              'reassignedCount': linkedItems.length,
            },
          );
        }
      } on LanMutationException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message)),
          );
        }
      } finally {
        if (mounted) setState(() => _isBusy = false);
      }
      return;
    }

    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Delete Category?',
      message: 'Remove "${category.name}" from the menu? No items are linked to it.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      await repo.deleteCategory(category.id);
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.menu,
          severity: AuditSeverity.warning,
          action: 'CATEGORY_DELETED',
          message: 'Deleted empty category "${category.name}".',
          metadata: {'deletedCategoryId': category.id},
        );
      }
    } on LanMutationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = _sorted(ref.watch(menuCategoriesProvider));
    final items = ref.watch(menuItemsProvider);
    final currentUser = ref.watch(currentUserProvider);
    final canEdit =
        currentUser != null &&
        currentUser.isActive &&
        (currentUser.role == UserRole.admin ||
            currentUser.permissions.canEditMenu);

    final itemCounts = <String, int>{};
    for (final item in items) {
      itemCounts[item.categoryId] = (itemCounts[item.categoryId] ?? 0) + 1;
    }

    final media = MediaQuery.sizeOf(context);
    final maxDialogWidth = (media.width - 32).clamp(280.0, 560.0);
    final maxDialogHeight = (media.height * 0.82).clamp(320.0, 640.0);

    return Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxDialogWidth,
          maxHeight: maxDialogHeight,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.burntSaffronSoft,
                      borderRadius: AppRadius.controlBorder,
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      LucideIcons.layers,
                      size: 18,
                      color: AppColors.burntSaffron,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Manage Categories',
                          style: AppTextStyles.h2.copyWith(
                            color: AppColors.textLightPrimary,
                          ),
                        ),
                        Text(
                          '${categories.length} categories configured',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.textLightMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(LucideIcons.x, size: 18),
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.minTouchTarget,
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                  ),
                ],
              ),
              if (!canEdit) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.warmAmberSoft,
                    borderRadius: AppRadius.controlBorder,
                    border: Border.all(
                      color: AppColors.warmAmber.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        LucideIcons.lock,
                        size: 16,
                        color: AppColors.burntSaffronPressed,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Read-only mode. Menu edit permission is required to modify categories.',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.obsidianSlate,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (canEdit) ...[
                const SizedBox(height: AppSpacing.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _newNameCtrl,
                        enabled: !_isBusy,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addCategory(categories),
                        onChanged: (_) {
                          if (_newNameError != null) {
                            setState(() => _newNameError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'New category name',
                          hintText: 'e.g., Wood-Fired Pizzas',
                          errorText: _newNameError,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    PgButton(
                      label: 'Add',
                      icon: LucideIcons.plus,
                      isLoading: _isBusy,
                      onPressed: () => _addCategory(categories),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              const Divider(),
              const SizedBox(height: AppSpacing.sm),
              Flexible(
                child: categories.isEmpty
                    ? const PgEmptyState(
                        title: 'No categories yet',
                        message: 'Add a category to start organizing menu dishes.',
                        icon: LucideIcons.layers,
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: categories.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, index) {
                          final cat = categories[index];
                          final count = itemCounts[cat.id] ?? 0;
                          final isEditing = _editingCategoryId == cat.id;

                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: AppSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.warmIvory,
                              borderRadius: AppRadius.controlBorder,
                              border: Border.all(
                                color: isEditing
                                    ? AppColors.burntSaffron
                                    : AppColors.borderLight,
                              ),
                            ),
                            child: isEditing
                                ? Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: _editNameCtrl,
                                          autofocus: true,
                                          onSubmitted: (_) =>
                                              _saveEdit(cat, categories),
                                          onChanged: (_) {
                                            if (_editNameError != null) {
                                              setState(
                                                () => _editNameError = null,
                                              );
                                            }
                                          },
                                          decoration: InputDecoration(
                                            isDense: true,
                                            labelText: 'Category name',
                                            errorText: _editNameError,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.xs),
                                      IconButton(
                                        tooltip: 'Save rename',
                                        onPressed: _isBusy
                                            ? null
                                            : () => _saveEdit(cat, categories),
                                        icon: const Icon(
                                          LucideIcons.check,
                                          size: 18,
                                          color: AppColors.deepTeal,
                                        ),
                                        constraints: const BoxConstraints(
                                          minWidth: AppSpacing.minTouchTarget,
                                          minHeight: AppSpacing.minTouchTarget,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Cancel rename',
                                        onPressed: _cancelEdit,
                                        icon: const Icon(
                                          LucideIcons.x,
                                          size: 18,
                                          color: AppColors.textLightMuted,
                                        ),
                                        constraints: const BoxConstraints(
                                          minWidth: AppSpacing.minTouchTarget,
                                          minHeight: AppSpacing.minTouchTarget,
                                        ),
                                      ),
                                    ],
                                  )
                                : LayoutBuilder(
                                    builder: (context, rowConstraints) {
                                      final stackActions =
                                          canEdit && rowConstraints.maxWidth < 430;
                                      final infoRow = Row(
                                        children: [
                                          Container(
                                            width: 28,
                                            height: 28,
                                            decoration: BoxDecoration(
                                              color: AppColors.pureSurface,
                                              borderRadius: AppRadius.pillBorder,
                                              border: Border.all(
                                                color: AppColors.borderLight,
                                              ),
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              '${index + 1}',
                                              style: AppTextStyles.monoSmall
                                                  .copyWith(
                                                    color: AppColors
                                                        .textLightSecondary,
                                                  ),
                                            ),
                                          ),
                                          const SizedBox(width: AppSpacing.md),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  cat.name,
                                                  style: AppTextStyles.bodyMedium
                                                      .copyWith(
                                                        color: cat.isActive
                                                            ? AppColors
                                                                  .textLightPrimary
                                                            : AppColors
                                                                  .textLightMuted,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                                const SizedBox(height: 2),
                                                Wrap(
                                                  spacing: AppSpacing.sm,
                                                  runSpacing: AppSpacing.xs,
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: [
                                                    Text(
                                                      '$count item${count == 1 ? '' : 's'}',
                                                      style: AppTextStyles
                                                          .monoSmall
                                                          .copyWith(
                                                            color: AppColors
                                                                .textLightMuted,
                                                          ),
                                                    ),
                                                    if (!cat.isActive)
                                                      const PgBadge(
                                                        label: 'Hidden',
                                                        tone:
                                                            PgBadgeTone.neutral,
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      );

                                      final actions = Wrap(
                                        alignment: WrapAlignment.end,
                                        children: [
                                          IconButton(
                                            tooltip: 'Move up',
                                            onPressed: (_isBusy || index == 0)
                                                ? null
                                                : () => _moveCategory(
                                                    categories,
                                                    index,
                                                    index - 1,
                                                  ),
                                            icon: const Icon(
                                              LucideIcons.arrowUp,
                                              size: 16,
                                            ),
                                            constraints: const BoxConstraints(
                                              minWidth:
                                                  AppSpacing.minTouchTarget,
                                              minHeight:
                                                  AppSpacing.minTouchTarget,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Move down',
                                            onPressed:
                                                (_isBusy ||
                                                    index ==
                                                        categories.length - 1)
                                                ? null
                                                : () => _moveCategory(
                                                    categories,
                                                    index,
                                                    index + 1,
                                                  ),
                                            icon: const Icon(
                                              LucideIcons.arrowDown,
                                              size: 16,
                                            ),
                                            constraints: const BoxConstraints(
                                              minWidth:
                                                  AppSpacing.minTouchTarget,
                                              minHeight:
                                                  AppSpacing.minTouchTarget,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: cat.isActive
                                                ? 'Hide category'
                                                : 'Show category',
                                            onPressed: _isBusy
                                                ? null
                                                : () => _toggleActive(
                                                    cat,
                                                    !cat.isActive,
                                                  ),
                                            icon: Icon(
                                              cat.isActive
                                                  ? LucideIcons.eye
                                                  : LucideIcons.eyeOff,
                                              size: 16,
                                              color: cat.isActive
                                                  ? AppColors.deepTeal
                                                  : AppColors.textLightMuted,
                                            ),
                                            constraints: const BoxConstraints(
                                              minWidth:
                                                  AppSpacing.minTouchTarget,
                                              minHeight:
                                                  AppSpacing.minTouchTarget,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Rename category',
                                            onPressed: _isBusy
                                                ? null
                                                : () => _startEdit(cat),
                                            icon: const Icon(
                                              LucideIcons.pencil,
                                              size: 16,
                                            ),
                                            constraints: const BoxConstraints(
                                              minWidth:
                                                  AppSpacing.minTouchTarget,
                                              minHeight:
                                                  AppSpacing.minTouchTarget,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Delete category',
                                            onPressed: _isBusy
                                                ? null
                                                : () => _deleteCategory(
                                                    cat,
                                                    categories,
                                                    items,
                                                  ),
                                            icon: const Icon(
                                              LucideIcons.trash2,
                                              size: 16,
                                              color: AppColors.crimson,
                                            ),
                                            constraints: const BoxConstraints(
                                              minWidth:
                                                  AppSpacing.minTouchTarget,
                                              minHeight:
                                                  AppSpacing.minTouchTarget,
                                            ),
                                          ),
                                        ],
                                      );

                                      if (!canEdit) return infoRow;
                                      if (stackActions) {
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            infoRow,
                                            const SizedBox(
                                              height: AppSpacing.xs,
                                            ),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: actions,
                                            ),
                                          ],
                                        );
                                      }
                                      return Row(
                                        children: [
                                          Expanded(child: infoRow),
                                          actions,
                                        ],
                                      );
                                    },
                                  ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  PgButton(
                    label: 'Done',
                    variant: PgButtonVariant.outline,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReassignDeleteDialog extends StatefulWidget {
  const _ReassignDeleteDialog({
    required this.category,
    required this.linkedItemCount,
    required this.targetCategories,
  });

  final MenuCategory category;
  final int linkedItemCount;
  final List<MenuCategory> targetCategories;

  @override
  State<_ReassignDeleteDialog> createState() => _ReassignDeleteDialogState();
}

class _ReassignDeleteDialogState extends State<_ReassignDeleteDialog> {
  late String _selectedTargetId;

  @override
  void initState() {
    super.initState();
    _selectedTargetId = widget.targetCategories.first.id;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.warmAmberSoft,
              borderRadius: AppRadius.controlBorder,
            ),
            alignment: Alignment.center,
            child: const Icon(
              LucideIcons.alertTriangle,
              size: 18,
              color: AppColors.warmAmber,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              'Reassign Items First',
              style: AppTextStyles.h2.copyWith(color: AppColors.textLightPrimary),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '"${widget.category.name}" has ${widget.linkedItemCount} linked item(s). Choose a category to move them into before deleting.',
              style: AppTextStyles.body.copyWith(
                color: AppColors.textLightSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            DropdownButtonFormField<String>(
              initialValue: _selectedTargetId,
              decoration: const InputDecoration(labelText: 'Reassign items to'),
              items: widget.targetCategories
                  .map(
                    (c) => DropdownMenuItem<String>(
                      value: c.id,
                      child: Text(c.name),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _selectedTargetId = value);
              },
            ),
          ],
        ),
      ),
      actions: [
        PgButton(
          label: 'Cancel',
          variant: PgButtonVariant.outline,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        PgButton(
          label: 'Reassign & Delete',
          variant: PgButtonVariant.danger,
          onPressed: () => Navigator.of(context).pop(_selectedTargetId),
        ),
      ],
    );
  }
}
