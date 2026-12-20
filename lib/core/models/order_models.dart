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
    this.isDone = false,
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
  final bool isDone;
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
    bool? isDone,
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
      isDone: isDone ?? this.isDone,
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
    'isDone': isDone,
    'isVoided': isVoided,
    'voidReason': voidReason,
    'dietaryType': dietaryType.wireValue,
  };

  factory OrderLineItem.fromJson(Map<String, dynamic> json) {
    final addOnsRaw = json['addOns'];
    return OrderLineItem(
      menuItemId: (json['menuItemId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      variantName: json['variantName']?.toString(),
      addOns: addOnsRaw is List
          ? addOnsRaw
                .whereType<Map>()
                .map((m) => OrderAddOn.fromJson(Map<String, dynamic>.from(m)))
                .toList()
          : const [],
      qty: (json['qty'] as num?)?.toInt() ?? 1,
      unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0,
      gstPercent: (json['gstPercent'] as num?)?.toDouble() ?? 5.0,
      notes: (json['notes'] ?? '').toString(),
      isDone: json['isDone'] as bool? ?? false,
      isVoided: json['isVoided'] as bool? ?? false,
      voidReason: (json['voidReason'] ?? '').toString(),
      dietaryType: DietaryType.fromWire(json['dietaryType']?.toString()),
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

  bool get isActiveOnKds =>
      status == KotStatus.newOrder ||
      status == KotStatus.preparing ||
      status == KotStatus.ready;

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
    DateTime? readyAt,
    DateTime? servedAt,
    String? notes,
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
      preparedAt: preparedAt ?? this.preparedAt,
      readyAt: readyAt ?? this.readyAt,
      servedAt: servedAt ?? this.servedAt,
      notes: notes ?? this.notes,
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
  };

  factory KotOrder.fromJson(Map<String, dynamic> json) {
    final itemsRaw = json['items'];
    return KotOrder(
      id: (json['id'] ?? '').toString(),
      kotNumber: (json['kotNumber'] ?? '').toString(),
      sessionId: json['sessionId']?.toString(),
      tableId: json['tableId']?.toString(),
      tableCode: json['tableCode']?.toString(),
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
      createdByUserId: (json['createdByUserId'] ?? '').toString(),
      createdByName: (json['createdByName'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt:
          DateTime.tryParse((json['updatedAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      preparedAt: json['preparedAt'] != null
          ? DateTime.tryParse(json['preparedAt'].toString())
          : null,
      readyAt: json['readyAt'] != null
          ? DateTime.tryParse(json['readyAt'].toString())
          : null,
      servedAt: json['servedAt'] != null
          ? DateTime.tryParse(json['servedAt'].toString())
          : null,
      notes: (json['notes'] ?? '').toString(),
    );
  }
}
