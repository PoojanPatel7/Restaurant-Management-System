import 'dart:math' as math;

/// Measurement unit for kitchen inventory & stock items.
enum StockUnit {
  kg('kg', 'kg', 'Kilograms'),
  gram('g', 'g', 'Grams'),
  liter('L', 'L', 'Liters'),
  ml('ml', 'ml', 'Milliliters'),
  pcs('pcs', 'pcs', 'Pieces'),
  pack('pack', 'pack', 'Packs'),
  box('box', 'box', 'Boxes'),
  bottle('btl', 'btl', 'Bottles'),
  tray('tray', 'tray', 'Trays'),
  portion('portion', 'portions', 'Portions');

  const StockUnit(this.wireValue, this.shortLabel, this.label);

  final String wireValue;
  final String shortLabel;
  final String label;

  static StockUnit fromWire(String? value) {
    final norm = (value ?? '').trim().toLowerCase();
    return StockUnit.values.firstWhere(
      (u) =>
          u.wireValue.toLowerCase() == norm ||
          u.name.toLowerCase() == norm ||
          u.shortLabel.toLowerCase() == norm,
      orElse: () => StockUnit.kg,
    );
  }

  /// Formats a decimal quantity compactly without noisy trailing zeroes.
  String formatQty(double qty) {
    final clean = qty.abs() < 0.0005 ? 0.0 : qty;
    final formatted = (clean - clean.roundToDouble()).abs() < 0.001
        ? clean.round().toString()
        : clean.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return '$formatted $shortLabel';
  }
}

/// Real-time stock availability health classification.
enum StockHealthStatus {
  outOfStock('outOfStock', 'Out of Stock'),
  lowStock('lowStock', 'Low Stock'),
  inStock('inStock', 'In Stock');

  const StockHealthStatus(this.wireValue, this.label);

  final String wireValue;
  final String label;
}

/// Stock ledger transaction direction and audit classification.
enum StockMovementType {
  stockIn('stockIn', 'Stock In (+)', '+ In', true),
  stockOut('stockOut', 'Stock Out (−)', '− Out', false),
  waste('waste', 'Wastage / Spoilage', '− Waste', false),
  auditAdjust('auditAdjust', 'Audit Count Adjust', 'Audit', true),
  saleDeduct('saleDeduct', 'Kitchen Issue', '− Issued', false),
  returnSupplier('returnSupplier', 'Vendor Return', '− Return', false);

  const StockMovementType(
    this.wireValue,
    this.label,
    this.shortLabel,
    this.defaultPositive,
  );

  final String wireValue;
  final String label;
  final String shortLabel;
  final bool defaultPositive;

  static StockMovementType fromWire(String? value) {
    final norm = (value ?? '').trim();
    return StockMovementType.values.firstWhere(
      (t) => t.wireValue == norm || t.name == norm,
      orElse: () => StockMovementType.auditAdjust,
    );
  }
}

/// Standard preset restaurant inventory categories and storage locations.
abstract final class StockPresets {
  static const List<String> categories = <String>[
    'Dairy & Cheese',
    'Produce & Vegetables',
    'Meat & Poultry',
    'Grains & Flours',
    'Spices & Oils',
    'Beverages & Coffee',
    'Bakery & Frozen',
    'Packaging & Supplies',
  ];

  static const List<String> storageLocations = <String>[
    'Walk-in Chiller',
    'Deep Freezer',
    'Dry Store Rack',
    'Spice & Oil Shelf',
    'Beverage & Bar Counter',
    'Prep Kitchen Line',
    'Packaging Bay',
  ];

  static const List<String> stockInReasons = <String>[
    'Morning Supplier Delivery',
    'Bulk Wholesale Restock',
    'Emergency Market Purchase',
    'Opening Stock Entry',
    'Kitchen Prep Batch',
  ];

  static const List<String> stockOutReasons = <String>[
    'Lunch Service Kitchen Issue',
    'Dinner Rush Kitchen Issue',
    'Daily Prep & Mise-en-Place',
    'Staff Meal Usage',
    'Takeaway Packaging Issue',
  ];

  static const List<String> wasteReasons = <String>[
    'Expired / Past Shelf Life',
    'Spoilage / Temperature Drop',
    'Prep Spillage / Burned',
    'Damaged Packaging',
    'Quality Rejection',
  ];
}

/// Tracked restaurant inventory SKU stored in `stock` collection & synced to cloud.
class StockItem {
  const StockItem({
    required this.id,
    required this.name,
    this.sku = '',
    this.category = 'General',
    this.unit = StockUnit.kg,
    this.currentQty = 0,
    this.minThreshold = 5,
    this.parLevel = 20,
    this.unitCost = 0,
    this.supplierName = '',
    this.supplierPhone = '',
    this.storageLocation = 'Dry Store Rack',
    this.linkedMenuItemIds = const [],
    this.notes = '',
    this.isActive = true,
    this.lastRestockedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String sku;
  final String category;
  final StockUnit unit;
  final double currentQty;
  final double minThreshold;
  final double parLevel;
  final double unitCost;
  final String supplierName;
  final String supplierPhone;
  final String storageLocation;
  final List<String> linkedMenuItemIds;
  final String notes;
  final bool isActive;
  final DateTime? lastRestockedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Current financial value of on-hand quantity (`currentQty * unitCost`).
  double get totalValue => double.parse((currentQty * unitCost).toStringAsFixed(2));

  /// Real-time stock status derived from [currentQty] vs [minThreshold].
  StockHealthStatus get healthStatus {
    if (currentQty <= 0.0001) return StockHealthStatus.outOfStock;
    if (currentQty <= minThreshold) return StockHealthStatus.lowStock;
    return StockHealthStatus.inStock;
  }

  bool get isOutOfStock => healthStatus == StockHealthStatus.outOfStock;
  bool get isLowStock => healthStatus == StockHealthStatus.lowStock;
  bool get needsAttention => isOutOfStock || isLowStock;

  /// 0.0..1.0 fill progress relative to target [parLevel].
  double get fillRatio {
    final target = parLevel > 0 ? parLevel : math.max(minThreshold * 2.5, 1.0);
    return (currentQty / target).clamp(0.0, 1.0);
  }

  /// Recommended reorder quantity to bring inventory back up to [parLevel].
  double get suggestedRestockQty {
    final target = parLevel > 0 ? parLevel : math.max(minThreshold * 2.0, 5.0);
    final diff = target - currentQty;
    if (diff <= 0.001) return 0;
    return double.parse(diff.toStringAsFixed(2));
  }

  /// Estimated purchase cost to top this SKU up to [parLevel].
  double get estimatedRestockCost =>
      double.parse((suggestedRestockQty * unitCost).toStringAsFixed(2));

  String get formattedQty => unit.formatQty(currentQty);

  String get formattedPar => unit.formatQty(parLevel);

  String get formattedMin => unit.formatQty(minThreshold);

  StockItem copyWith({
    String? id,
    String? name,
    String? sku,
    String? category,
    StockUnit? unit,
    double? currentQty,
    double? minThreshold,
    double? parLevel,
    double? unitCost,
    String? supplierName,
    String? supplierPhone,
    String? storageLocation,
    List<String>? linkedMenuItemIds,
    String? notes,
    bool? isActive,
    DateTime? lastRestockedAt,
    bool clearLastRestockedAt = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return StockItem(
      id: id ?? this.id,
      name: name ?? this.name,
      sku: sku ?? this.sku,
      category: category ?? this.category,
      unit: unit ?? this.unit,
      currentQty: currentQty ?? this.currentQty,
      minThreshold: minThreshold ?? this.minThreshold,
      parLevel: parLevel ?? this.parLevel,
      unitCost: unitCost ?? this.unitCost,
      supplierName: supplierName ?? this.supplierName,
      supplierPhone: supplierPhone ?? this.supplierPhone,
      storageLocation: storageLocation ?? this.storageLocation,
      linkedMenuItemIds: linkedMenuItemIds ?? this.linkedMenuItemIds,
      notes: notes ?? this.notes,
      isActive: isActive ?? this.isActive,
      lastRestockedAt: clearLastRestockedAt
          ? null
          : (lastRestockedAt ?? this.lastRestockedAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sku': sku,
    'category': category,
    'unit': unit.wireValue,
    'currentQty': currentQty,
    'minThreshold': minThreshold,
    'parLevel': parLevel,
    'unitCost': unitCost,
    'supplierName': supplierName,
    'supplierPhone': supplierPhone,
    'storageLocation': storageLocation,
    'linkedMenuItemIds': linkedMenuItemIds,
    'notes': notes,
    'isActive': isActive,
    if (lastRestockedAt != null)
      'lastRestockedAt': lastRestockedAt!.toUtc().toIso8601String(),
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory StockItem.fromJson(Map<String, dynamic> json) {
    final linkedRaw =
        json['linkedMenuItemIds'] ?? json['linked_menu_item_ids'];
    final lastRestockRaw =
        json['lastRestockedAt'] ?? json['last_restocked_at'];
    final now = DateTime.now().toUtc();
    return StockItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      sku: (json['sku'] ?? '').toString(),
      category: (json['category'] ?? 'General').toString(),
      unit: StockUnit.fromWire(json['unit']?.toString()),
      currentQty:
          ((json['currentQty'] ?? json['current_qty']) as num?)?.toDouble() ??
          0.0,
      minThreshold:
          ((json['minThreshold'] ?? json['min_threshold']) as num?)
              ?.toDouble() ??
          5.0,
      parLevel:
          ((json['parLevel'] ?? json['par_level']) as num?)?.toDouble() ?? 20.0,
      unitCost:
          ((json['unitCost'] ?? json['unit_cost']) as num?)?.toDouble() ?? 0.0,
      supplierName:
          (json['supplierName'] ?? json['supplier_name'] ?? '').toString(),
      supplierPhone:
          (json['supplierPhone'] ?? json['supplier_phone'] ?? '').toString(),
      storageLocation:
          (json['storageLocation'] ??
                  json['storage_location'] ??
                  'Dry Store Rack')
              .toString(),
      linkedMenuItemIds: linkedRaw is List
          ? linkedRaw
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList(growable: false)
          : const [],
      notes: (json['notes'] ?? '').toString(),
      isActive: (json['isActive'] ?? json['is_active']) as bool? ?? true,
      lastRestockedAt: lastRestockRaw != null
          ? DateTime.tryParse(lastRestockRaw.toString())
          : null,
      createdAt:
          DateTime.tryParse(
            (json['createdAt'] ?? json['created_at'] ?? '').toString(),
          ) ??
          now,
      updatedAt:
          DateTime.tryParse(
            (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
          ) ??
          now,
    );
  }
}

/// Immutable stock adjustment / add / minus audit ledger entry.
class StockMovement {
  const StockMovement({
    required this.id,
    required this.stockItemId,
    required this.stockItemName,
    this.unit = StockUnit.kg,
    required this.type,
    required this.quantityDelta,
    required this.quantityBefore,
    required this.quantityAfter,
    this.unitCost = 0,
    this.totalCost = 0,
    this.reason = '',
    this.referenceNote = '',
    this.supplierName = '',
    this.performedByUserId = 'system',
    this.performedByName = 'System',
    required this.createdAt,
    this.idempotencyKey,
  });

  final String id;
  final String stockItemId;
  final String stockItemName;
  final StockUnit unit;
  final StockMovementType type;
  final double quantityDelta;
  final double quantityBefore;
  final double quantityAfter;
  final double unitCost;
  final double totalCost;
  final String reason;
  final String referenceNote;
  final String supplierName;
  final String performedByUserId;
  final String performedByName;
  final DateTime createdAt;
  final String? idempotencyKey;

  bool get isAddition => quantityDelta > 0;
  bool get isDeduction => quantityDelta < 0;

  String get formattedDelta {
    final absFormatted = unit.formatQty(quantityDelta.abs());
    if (quantityDelta > 0) return '+$absFormatted';
    if (quantityDelta < 0) return '−$absFormatted';
    return absFormatted;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'stockItemId': stockItemId,
    'stockItemName': stockItemName,
    'unit': unit.wireValue,
    'type': type.wireValue,
    'quantityDelta': quantityDelta,
    'quantityBefore': quantityBefore,
    'quantityAfter': quantityAfter,
    'unitCost': unitCost,
    'totalCost': totalCost,
    'reason': reason,
    'referenceNote': referenceNote,
    'supplierName': supplierName,
    'performedByUserId': performedByUserId,
    'performedByName': performedByName,
    'createdAt': createdAt.toUtc().toIso8601String(),
    if (idempotencyKey != null) 'idempotencyKey': idempotencyKey,
  };

  factory StockMovement.fromJson(Map<String, dynamic> json) {
    final delta =
        ((json['quantityDelta'] ?? json['quantity_delta']) as num?)
            ?.toDouble() ??
        0.0;
    final unitCost =
        ((json['unitCost'] ?? json['unit_cost']) as num?)?.toDouble() ?? 0.0;
    final totalCost =
        ((json['totalCost'] ?? json['total_cost']) as num?)?.toDouble() ??
        double.parse((delta.abs() * unitCost).toStringAsFixed(2));
    return StockMovement(
      id: (json['id'] ?? '').toString(),
      stockItemId:
          (json['stockItemId'] ?? json['stock_item_id'] ?? '').toString(),
      stockItemName:
          (json['stockItemName'] ?? json['stock_item_name'] ?? '').toString(),
      unit: StockUnit.fromWire(json['unit']?.toString()),
      type: StockMovementType.fromWire(
        (json['type'] ?? json['movement_type'])?.toString(),
      ),
      quantityDelta: delta,
      quantityBefore:
          ((json['quantityBefore'] ?? json['quantity_before']) as num?)
              ?.toDouble() ??
          0.0,
      quantityAfter:
          ((json['quantityAfter'] ?? json['quantity_after']) as num?)
              ?.toDouble() ??
          0.0,
      unitCost: unitCost,
      totalCost: totalCost,
      reason: (json['reason'] ?? '').toString(),
      referenceNote:
          (json['referenceNote'] ?? json['reference_note'] ?? '').toString(),
      supplierName:
          (json['supplierName'] ?? json['supplier_name'] ?? '').toString(),
      performedByUserId:
          (json['performedByUserId'] ??
                  json['performed_by_user_id'] ??
                  'system')
              .toString(),
      performedByName:
          (json['performedByName'] ?? json['performed_by_name'] ?? 'System')
              .toString(),
      createdAt:
          DateTime.tryParse(
            (json['createdAt'] ?? json['created_at'] ?? '').toString(),
          ) ??
          DateTime.now().toUtc(),
      idempotencyKey:
          (json['idempotencyKey'] ?? json['idempotency_key'])?.toString(),
    );
  }
}

/// Input descriptor for batch stock adjustments (e.g. Restock Planner / Physical Audit).
class StockAdjustmentInput {
  const StockAdjustmentInput({
    required this.stockItemId,
    required this.delta,
    required this.type,
    this.reason = '',
    this.referenceNote = '',
    this.unitCostOverride,
    this.supplierName,
  });

  final String stockItemId;
  final double delta;
  final StockMovementType type;
  final String reason;
  final String referenceNote;
  final double? unitCostOverride;
  final String? supplierName;
}
