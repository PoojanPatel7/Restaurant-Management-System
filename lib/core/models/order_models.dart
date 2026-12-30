import 'menu_models.dart';

/// Selected add-on attached to an [OrderLineItem].
class OrderAddOn {
  const OrderAddOn({required this.name, required this.price});

  final String name;
  final double price;

  Map<String, dynamic> toJson() => {'name': name, 'price': price};

  factory OrderAddOn.fromJson(Map<String, dynamic> json) => OrderAddOn(
    name: (json['name'] ?? '').toString(),
    price: (json['price'] as num?)?.toDouble() ?? 0,
  );
}

/// Line item used in customer QR draft carts, KOT tickets, and bills.
class OrderLineItem {
  const OrderLineItem({
    required this.menuItemId,
    required this.name,
    this.variantName,
    this.addOns = const [],
    required this.qty,
    required this.unitPrice,
    this.gstPercent = 5.0,
    this.notes = '',
    this.prepTags = const [],
    this.isDone = false,
    this.readyAt,
    this.isServed = false,
    this.servedAt,
    this.isVoided = false,
    this.voidReason = '',
    this.dietaryType = DietaryType.veg,
  });

  final String menuItemId;
  final String name;
  final String? variantName;
  final List<OrderAddOn> addOns;
  final int qty;
  final double unitPrice;
  final double gstPercent;
  final String notes;
  final List<String> prepTags;
  final bool isDone;
  final DateTime? readyAt;
  final bool isServed;
  final DateTime? servedAt;
  final bool isVoided;
  final String voidReason;
  final DietaryType dietaryType;

  /// Sum of selected add-ons for a single unit.
  double get addOnsUnitTotal => addOns.fold<double>(0, (s, a) => s + a.price);

  /// Effective price for one unit including selected add-ons.
  double get effectiveUnitPrice => unitPrice + addOnsUnitTotal;

  /// Line subtotal before GST (0 when voided).
  double get lineSubtotal => isVoided ? 0 : effectiveUnitPrice * qty;

  /// Line GST tax amount (0 when voided).
  double get lineTax => lineSubtotal * (gstPercent / 100);

  /// Line total including GST (0 when voided).
  double get lineTotal => lineSubtotal + lineTax;

  OrderLineItem copyWith({
    String? menuItemId,
    String? name,
    String? variantName,
    List<OrderAddOn>? addOns,
    int? qty,
    double? unitPrice,
    double? gstPercent,
    String? notes,
    List<String>? prepTags,
    bool? isDone,
    DateTime? readyAt,
    bool clearReadyAt = false,
    bool? isServed,
    DateTime? servedAt,
    bool clearServedAt = false,
    bool? isVoided,
    String? voidReason,
    DietaryType? dietaryType,
  }) {
    return OrderLineItem(
      menuItemId: menuItemId ?? this.menuItemId,
      name: name ?? this.name,
      variantName: variantName ?? this.variantName,
      addOns: addOns ?? this.addOns,
      qty: qty ?? this.qty,
      unitPrice: unitPrice ?? this.unitPrice,
      gstPercent: gstPercent ?? this.gstPercent,
      notes: notes ?? this.notes,
      prepTags: prepTags ?? this.prepTags,
      isDone: isDone ?? this.isDone,
      readyAt: clearReadyAt ? null : (readyAt ?? this.readyAt),
      isServed: isServed ?? this.isServed,
      servedAt: clearServedAt ? null : (servedAt ?? this.servedAt),
      isVoided: isVoided ?? this.isVoided,
      voidReason: voidReason ?? this.voidReason,
      dietaryType: dietaryType ?? this.dietaryType,
    );
  }

  Map<String, dynamic> toJson() => {
    'menuItemId': menuItemId,
    'name': name,
    'variantName': variantName,
    'addOns': addOns.map((a) => a.toJson()).toList(),
    'qty': qty,
    'unitPrice': unitPrice,
    'gstPercent': gstPercent,
    'notes': notes,
    'prepTags': prepTags,
    'isDone': isDone,
    if (readyAt != null) 'readyAt': readyAt!.toIso8601String(),
    'isServed': isServed,
    if (servedAt != null) 'servedAt': servedAt!.toIso8601String(),
    'isVoided': isVoided,
    'voidReason': voidReason,
    'dietaryType': dietaryType.wireValue,
  };

  factory OrderLineItem.fromJson(Map<String, dynamic> json) {
    final addOnsRaw = json['addOns'] ?? json['add_ons'];
    final prepTagsRaw = json['prepTags'] ?? json['prep_tags'];
    return OrderLineItem(
      menuItemId: (json['menuItemId'] ?? json['menu_item_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      variantName: (json['variantName'] ?? json['variant_name'])?.toString(),
      addOns: addOnsRaw is List
          ? addOnsRaw
                .whereType<Map>()
                .map((m) => OrderAddOn.fromJson(Map<String, dynamic>.from(m)))
                .toList()
          : const [],
      qty: (json['qty'] as num?)?.toInt() ?? 1,
      unitPrice:
          ((json['unitPrice'] ?? json['unit_price']) as num?)?.toDouble() ?? 0,
      gstPercent:
          ((json['gstPercent'] ?? json['gst_percent']) as num?)?.toDouble() ??
          5.0,
      notes: (json['notes'] ?? '').toString(),
      prepTags: prepTagsRaw is List
          ? prepTagsRaw
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList(growable: false)
          : const [],
      isDone: (json['isDone'] ?? json['is_done']) as bool? ?? false,
      readyAt: (json['readyAt'] ?? json['ready_at']) != null
          ? DateTime.tryParse((json['readyAt'] ?? json['ready_at']).toString())
          : null,
      isServed: (json['isServed'] ?? json['is_served']) as bool? ?? false,
      servedAt: (json['servedAt'] ?? json['served_at']) != null
          ? DateTime.tryParse(
              (json['servedAt'] ?? json['served_at']).toString(),
            )
          : null,
      isVoided: (json['isVoided'] ?? json['is_voided']) as bool? ?? false,
      voidReason: (json['voidReason'] ?? json['void_reason'] ?? '').toString(),
      dietaryType: DietaryType.fromWire(
        (json['dietaryType'] ?? json['dietary_type'])?.toString(),
      ),
    );
  }
}

/// Originating workflow for a Kitchen Order Ticket.
enum KotSource {
  table('table', 'Table'),
  customerSelfOrder('customerSelfOrder', 'Customer QR'),
  takeawayDirectBill('takeawayDirectBill', 'Takeaway / Direct');

  const KotSource(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static KotSource fromWire(String? value) {
    return KotSource.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => KotSource.table,
    );
  }
}

/// Kitchen preparation workflow state for a KOT ticket.
enum KotStatus {
  newOrder('newOrder', 'New'),
  preparing('preparing', 'Preparing'),
  ready('ready', 'Ready'),
  served('served', 'Served'),
  voided('voided', 'Voided');

  const KotStatus(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static KotStatus fromWire(String? value) {
    return KotStatus.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => KotStatus.newOrder,
    );
  }
}

/// Kitchen Order Ticket stored in `kots.json`.
class KotOrder {
  const KotOrder({
    required this.id,
    required this.kotNumber,
    this.sessionId,
    this.tableId,
    this.tableCode,
    this.source = KotSource.table,
    this.status = KotStatus.newOrder,
    required this.items,
    required this.createdByUserId,
    required this.createdByName,
    required this.createdAt,
    required this.updatedAt,
    this.preparedAt,
    this.readyAt,
    this.servedAt,
    this.notes = '',
    this.idempotencyKey,
  });

  final String id;
  final String kotNumber;
  final String? sessionId;
  final String? tableId;
  final String? tableCode;
  final KotSource source;
  final KotStatus status;
  final List<OrderLineItem> items;
  final String createdByUserId;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? preparedAt;
  final DateTime? readyAt;
  final DateTime? servedAt;
  final String notes;
  final String? idempotencyKey;

  bool get isActiveOnKds =>
      status == KotStatus.newOrder ||
      status == KotStatus.preparing ||
      status == KotStatus.ready;

  List<OrderLineItem> get activeItems =>
      items.where((i) => !i.isVoided).toList(growable: false);

  bool isItemEffectivelyServed(OrderLineItem item) =>
      item.isVoided || item.isServed || status == KotStatus.served;

  bool isItemEffectivelyReadyForPickup(OrderLineItem item) =>
      !item.isVoided &&
      !isItemEffectivelyServed(item) &&
      (status == KotStatus.ready || item.isDone);

  bool isItemStillCooking(OrderLineItem item) =>
      !item.isVoided &&
      !isItemEffectivelyServed(item) &&
      !isItemEffectivelyReadyForPickup(item);

  List<OrderLineItem> get readyForPickupItems =>
      activeItems.where(isItemEffectivelyReadyForPickup).toList(growable: false);

  List<OrderLineItem> get cookingItems =>
      activeItems.where(isItemStillCooking).toList(growable: false);

  int get readyItemLineCount =>
      activeItems.where(isItemEffectivelyReadyForPickup).length;

  int get cookingItemLineCount =>
      activeItems.where(isItemStillCooking).length;

  bool get hasItemsReadyForPickup =>
      status != KotStatus.voided &&
      status != KotStatus.served &&
      activeItems.any(isItemEffectivelyReadyForPickup);

  int get servedItemLineCount =>
      activeItems.where(isItemEffectivelyServed).length;

  int get unservedItemLineCount =>
      activeItems.where((i) => !isItemEffectivelyServed(i)).length;

  bool get areAllItemsServed =>
      status == KotStatus.voided || activeItems.every(isItemEffectivelyServed);

  bool get isPartiallyServed =>
      status != KotStatus.voided &&
      !areAllItemsServed &&
      activeItems.any((i) => i.isServed);

  String itemStageLabel(OrderLineItem item) {
    if (item.isVoided) return 'Voided';
    if (isItemEffectivelyServed(item)) return 'Served';
    if (status == KotStatus.ready || item.isDone) return 'Ready';
    if (status == KotStatus.preparing) return 'Preparing';
    return 'Processing';
  }

  KotOrder copyWith({
    String? id,
    String? kotNumber,
    String? sessionId,
    String? tableId,
    String? tableCode,
    KotSource? source,
    KotStatus? status,
    List<OrderLineItem>? items,
    String? createdByUserId,
    String? createdByName,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? preparedAt,
    bool clearPreparedAt = false,
    DateTime? readyAt,
    bool clearReadyAt = false,
    DateTime? servedAt,
    bool clearServedAt = false,
    String? notes,
    String? idempotencyKey,
  }) {
    return KotOrder(
      id: id ?? this.id,
      kotNumber: kotNumber ?? this.kotNumber,
      sessionId: sessionId ?? this.sessionId,
      tableId: tableId ?? this.tableId,
      tableCode: tableCode ?? this.tableCode,
      source: source ?? this.source,
      status: status ?? this.status,
      items: items ?? this.items,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByName: createdByName ?? this.createdByName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      preparedAt: clearPreparedAt ? null : (preparedAt ?? this.preparedAt),
      readyAt: clearReadyAt ? null : (readyAt ?? this.readyAt),
      servedAt: clearServedAt ? null : (servedAt ?? this.servedAt),
      notes: notes ?? this.notes,
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kotNumber': kotNumber,
    'sessionId': sessionId,
    'tableId': tableId,
    'tableCode': tableCode,
    'source': source.wireValue,
    'status': status.wireValue,
    'items': items.map((i) => i.toJson()).toList(),
    'createdByUserId': createdByUserId,
    'createdByName': createdByName,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'preparedAt': preparedAt?.toIso8601String(),
    'readyAt': readyAt?.toIso8601String(),
    'servedAt': servedAt?.toIso8601String(),
    'notes': notes,
    if (idempotencyKey != null) 'idempotencyKey': idempotencyKey,
  };

  factory KotOrder.fromJson(Map<String, dynamic> json) {
    final itemsRaw = json['items'];
    final preparedRaw = json['preparedAt'] ?? json['prepared_at'];
    final readyRaw = json['readyAt'] ?? json['ready_at'];
    final servedRaw = json['servedAt'] ?? json['served_at'];
    return KotOrder(
      id: (json['id'] ?? '').toString(),
      kotNumber: (json['kotNumber'] ?? json['kot_number'] ?? '').toString(),
      sessionId: (json['sessionId'] ?? json['session_id'])?.toString(),
      tableId: (json['tableId'] ?? json['table_id'])?.toString(),
      tableCode: (json['tableCode'] ?? json['table_code'])?.toString(),
      source: KotSource.fromWire(json['source']?.toString()),
      status: KotStatus.fromWire(json['status']?.toString()),
      items: itemsRaw is List
          ? itemsRaw
                .whereType<Map>()
                .map(
                  (m) => OrderLineItem.fromJson(Map<String, dynamic>.from(m)),
                )
                .toList()
          : const [],
      createdByUserId:
          (json['createdByUserId'] ?? json['created_by_user_id'] ?? '')
              .toString(),
      createdByName:
          (json['createdByName'] ?? json['created_by_name'] ?? '').toString(),
      createdAt:
          DateTime.tryParse(
            (json['createdAt'] ?? json['created_at'] ?? '').toString(),
          ) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt:
          DateTime.tryParse(
            (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
          ) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      preparedAt: preparedRaw != null
          ? DateTime.tryParse(preparedRaw.toString())
          : null,
      readyAt: readyRaw != null ? DateTime.tryParse(readyRaw.toString()) : null,
      servedAt: servedRaw != null
          ? DateTime.tryParse(servedRaw.toString())
          : null,
      notes: (json['notes'] ?? '').toString(),
      idempotencyKey:
          (json['idempotencyKey'] ?? json['idempotency_key'])?.toString(),
    );
  }
}
