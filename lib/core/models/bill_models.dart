import 'order_models.dart';

/// Origin type of a finalized invoice/bill.
enum OrderType {
  table('table', 'Dine-In'),
  directCounter('directCounter', 'Direct Counter'),
  takeaway('takeaway', 'Takeaway');

  const OrderType(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static OrderType fromWire(String? value) {
    return OrderType.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => OrderType.table,
    );
  }
}

/// Discount calculation method applied to a bill subtotal.
enum DiscountType {
  none('none', 'None'),
  flatInr('flatInr', 'Flat ₹'),
  percent('percent', 'Percent %');

  const DiscountType(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static DiscountType fromWire(String? value) {
    return DiscountType.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => DiscountType.none,
    );
  }
}

/// Supported payment settlement tenders.
enum PaymentMode {
  cash('cash', 'Cash'),
  upi('upi', 'UPI'),
  card('card', 'Card'),
  split('split', 'Split');

  const PaymentMode(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static PaymentMode fromWire(String? value) {
    return PaymentMode.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => PaymentMode.cash,
    );
  }
}

/// Finalized GST bill stored in `bills.json`.
class BillModel {
  const BillModel({
    required this.id,
    required this.billNumber,
    this.orderType = OrderType.table,
    this.sessionId,
    this.tableId,
    this.tableCode,
    required this.items,
    required this.subtotal,
    this.gstEnabled = true,
    this.cgstAmount = 0,
    this.sgstAmount = 0,
    this.totalTax = 0,
    this.discountType = DiscountType.none,
    this.discountValue = 0,
    this.discountAmount = 0,
    required this.grandTotal,
    this.paymentMode = PaymentMode.cash,
    this.paymentBreakdown = const {},
    this.cashReceived = 0,
    this.changeDue = 0,
    required this.createdByUserId,
    required this.createdByName,
    required this.createdAt,
    this.isVoided = false,
    this.voidReason = '',
    this.voidedByUserId,
    this.voidedAt,
    this.customerName = '',
    this.customerPhone = '',
    this.notes = '',
    this.idempotencyKey,
    this.originMode = 'cloud',
    this.taxBreakdown = const {},
  });

  final String id;
  final String billNumber;
  final OrderType orderType;
  final String? sessionId;
  final String? tableId;
  final String? tableCode;
  final List<OrderLineItem> items;
  final double subtotal;
  final bool gstEnabled;
  final double cgstAmount;
  final double sgstAmount;
  final double totalTax;
  final DiscountType discountType;
  final double discountValue;
  final double discountAmount;
  final double grandTotal;
  final PaymentMode paymentMode;
  final Map<String, double> paymentBreakdown;
  final double cashReceived;
  final double changeDue;
  final String createdByUserId;
  final String createdByName;
  final DateTime createdAt;
  final bool isVoided;
  final String voidReason;
  final String? voidedByUserId;
  final DateTime? voidedAt;
  final String customerName;
  final String customerPhone;
  final String notes;
  final String? idempotencyKey;
  final String originMode;
  final Map<String, dynamic> taxBreakdown;

  bool get isOfflineSeries => billNumber.startsWith('OFF-');

  BillModel copyWith({
    String? id,
    String? billNumber,
    OrderType? orderType,
    String? sessionId,
    String? tableId,
    String? tableCode,
    List<OrderLineItem>? items,
    double? subtotal,
    bool? gstEnabled,
    double? cgstAmount,
    double? sgstAmount,
    double? totalTax,
    DiscountType? discountType,
    double? discountValue,
    double? discountAmount,
    double? grandTotal,
    PaymentMode? paymentMode,
    Map<String, double>? paymentBreakdown,
    double? cashReceived,
    double? changeDue,
    String? createdByUserId,
    String? createdByName,
    DateTime? createdAt,
    bool? isVoided,
    String? voidReason,
    String? voidedByUserId,
    DateTime? voidedAt,
    String? customerName,
    String? customerPhone,
    String? notes,
    String? idempotencyKey,
    String? originMode,
    Map<String, dynamic>? taxBreakdown,
  }) {
    return BillModel(
      id: id ?? this.id,
      billNumber: billNumber ?? this.billNumber,
      orderType: orderType ?? this.orderType,
      sessionId: sessionId ?? this.sessionId,
      tableId: tableId ?? this.tableId,
      tableCode: tableCode ?? this.tableCode,
      items: items ?? this.items,
      subtotal: subtotal ?? this.subtotal,
      gstEnabled: gstEnabled ?? this.gstEnabled,
      cgstAmount: cgstAmount ?? this.cgstAmount,
      sgstAmount: sgstAmount ?? this.sgstAmount,
      totalTax: totalTax ?? this.totalTax,
      discountType: discountType ?? this.discountType,
      discountValue: discountValue ?? this.discountValue,
      discountAmount: discountAmount ?? this.discountAmount,
      grandTotal: grandTotal ?? this.grandTotal,
      paymentMode: paymentMode ?? this.paymentMode,
      paymentBreakdown: paymentBreakdown ?? this.paymentBreakdown,
      cashReceived: cashReceived ?? this.cashReceived,
      changeDue: changeDue ?? this.changeDue,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByName: createdByName ?? this.createdByName,
      createdAt: createdAt ?? this.createdAt,
      isVoided: isVoided ?? this.isVoided,
      voidReason: voidReason ?? this.voidReason,
      voidedByUserId: voidedByUserId ?? this.voidedByUserId,
      voidedAt: voidedAt ?? this.voidedAt,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      notes: notes ?? this.notes,
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
      originMode: originMode ?? this.originMode,
      taxBreakdown: taxBreakdown ?? this.taxBreakdown,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'billNumber': billNumber,
    'orderType': orderType.wireValue,
    'sessionId': sessionId,
    'tableId': tableId,
    'tableCode': tableCode,
    'items': items.map((i) => i.toJson()).toList(),
    'subtotal': subtotal,
    'gstEnabled': gstEnabled,
    'cgstAmount': cgstAmount,
    'sgstAmount': sgstAmount,
    'totalTax': totalTax,
    'discountType': discountType.wireValue,
    'discountValue': discountValue,
    'discountAmount': discountAmount,
    'grandTotal': grandTotal,
    'paymentMode': paymentMode.wireValue,
    'paymentBreakdown': paymentBreakdown,
    'cashReceived': cashReceived,
    'changeDue': changeDue,
    'createdByUserId': createdByUserId,
    'createdByName': createdByName,
    'createdAt': createdAt.toIso8601String(),
    'isVoided': isVoided,
    'voidReason': voidReason,
    'voidedByUserId': voidedByUserId,
    if (voidedAt != null) 'voidedAt': voidedAt!.toIso8601String(),
    'customerName': customerName,
    'customerPhone': customerPhone,
    'notes': notes,
    if (idempotencyKey != null) 'idempotencyKey': idempotencyKey,
    'originMode': originMode,
    if (taxBreakdown.isNotEmpty) 'taxBreakdown': taxBreakdown,
  };

  factory BillModel.fromJson(Map<String, dynamic> json) {
    final itemsRaw = json['items'];
    final breakdownRaw = json['paymentBreakdown'] ?? json['payment_breakdown'];
    final taxBreakdownRaw = json['taxBreakdown'] ?? json['tax_breakdown'];
    final voidedAtRaw = json['voidedAt'] ?? json['voided_at'];
    final breakdown = <String, double>{};
    if (breakdownRaw is Map) {
      for (final entry in breakdownRaw.entries) {
        breakdown[entry.key.toString()] = (entry.value as num?)?.toDouble() ?? 0;
      }
    }
    return BillModel(
      id: (json['id'] ?? '').toString(),
      billNumber: (json['billNumber'] ?? json['bill_number'] ?? '').toString(),
      orderType: OrderType.fromWire(
        (json['orderType'] ?? json['order_type'])?.toString(),
      ),
      sessionId: (json['sessionId'] ?? json['session_id'])?.toString(),
      tableId: (json['tableId'] ?? json['table_id'])?.toString(),
      tableCode: (json['tableCode'] ?? json['table_code'])?.toString(),
      items: itemsRaw is List
          ? itemsRaw
                .whereType<Map>()
                .map(
                  (m) => OrderLineItem.fromJson(Map<String, dynamic>.from(m)),
                )
                .toList()
          : const [],
      subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
      gstEnabled:
          (json['gstEnabled'] ?? json['gst_enabled']) as bool? ?? true,
      cgstAmount:
          ((json['cgstAmount'] ?? json['cgst_amount']) as num?)?.toDouble() ??
          0,
      sgstAmount:
          ((json['sgstAmount'] ?? json['sgst_amount']) as num?)?.toDouble() ??
          0,
      totalTax:
          ((json['totalTax'] ?? json['total_tax']) as num?)?.toDouble() ?? 0,
      discountType: DiscountType.fromWire(
        (json['discountType'] ?? json['discount_type'])?.toString(),
      ),
      discountValue:
          ((json['discountValue'] ?? json['discount_value']) as num?)
              ?.toDouble() ??
          0,
      discountAmount:
          ((json['discountAmount'] ?? json['discount_amount']) as num?)
              ?.toDouble() ??
          0,
      grandTotal:
          ((json['grandTotal'] ?? json['grand_total']) as num?)?.toDouble() ??
          0,
      paymentMode: PaymentMode.fromWire(
        (json['paymentMode'] ?? json['payment_mode'])?.toString(),
      ),
      paymentBreakdown: breakdown,
      cashReceived:
          ((json['cashReceived'] ?? json['cash_received']) as num?)
              ?.toDouble() ??
          0,
      changeDue:
          ((json['changeDue'] ?? json['change_due']) as num?)?.toDouble() ?? 0,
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
      isVoided: (json['isVoided'] ?? json['is_voided']) as bool? ?? false,
      voidReason:
          (json['voidReason'] ?? json['void_reason'] ?? '').toString(),
      voidedByUserId:
          (json['voidedByUserId'] ?? json['voided_by_user_id'])?.toString(),
      voidedAt: voidedAtRaw != null
          ? DateTime.tryParse(voidedAtRaw.toString())
          : null,
      customerName:
          (json['customerName'] ?? json['customer_name'] ?? '').toString(),
      customerPhone:
          (json['customerPhone'] ?? json['customer_phone'] ?? '').toString(),
      notes: (json['notes'] ?? '').toString(),
      idempotencyKey:
          (json['idempotencyKey'] ?? json['idempotency_key'])?.toString(),
      originMode:
          (json['originMode'] ?? json['origin_mode'] ?? 'cloud').toString(),
      taxBreakdown: taxBreakdownRaw is Map
          ? Map<String, dynamic>.from(taxBreakdownRaw)
          : const {},
    );
  }
}

/// Operating expense record stored for Profit & Loss reports.
class ExpenseItem {
  const ExpenseItem({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    this.paymentMode = PaymentMode.cash,
    this.notes = '',
    required this.date,
    required this.createdByUserId,
    this.createdByName = '',
    required this.createdAt,
    this.idempotencyKey,
  });

  final String id;
  final String title;
  final String category;
  final double amount;
  final PaymentMode paymentMode;
  final String notes;
  final DateTime date;
  final String createdByUserId;
  final String createdByName;
  final DateTime createdAt;
  final String? idempotencyKey;

  ExpenseItem copyWith({
    String? id,
    String? title,
    String? category,
    double? amount,
    PaymentMode? paymentMode,
    String? notes,
    DateTime? date,
    String? createdByUserId,
    String? createdByName,
    DateTime? createdAt,
    String? idempotencyKey,
  }) {
    return ExpenseItem(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      amount: amount ?? this.amount,
      paymentMode: paymentMode ?? this.paymentMode,
      notes: notes ?? this.notes,
      date: date ?? this.date,
      createdByUserId: createdByUserId ?? this.createdByUserId,
      createdByName: createdByName ?? this.createdByName,
      createdAt: createdAt ?? this.createdAt,
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'category': category,
    'amount': amount,
    'paymentMode': paymentMode.wireValue,
    'notes': notes,
    'date': date.toIso8601String(),
    'createdByUserId': createdByUserId,
    'createdByName': createdByName,
    'createdAt': createdAt.toIso8601String(),
    if (idempotencyKey != null) 'idempotencyKey': idempotencyKey,
  };

  factory ExpenseItem.fromJson(Map<String, dynamic> json) => ExpenseItem(
    id: (json['id'] ?? '').toString(),
    title: (json['title'] ?? '').toString(),
    category: (json['category'] ?? 'General').toString(),
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    paymentMode: PaymentMode.fromWire(
      (json['paymentMode'] ?? json['payment_mode'])?.toString(),
    ),
    notes: (json['notes'] ?? '').toString(),
    date:
        DateTime.tryParse(
          (json['date'] ?? json['expenseDate'] ?? json['expense_date'] ?? '')
              .toString(),
        ) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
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
    idempotencyKey:
        (json['idempotencyKey'] ?? json['idempotency_key'])?.toString(),
  );
}

/// Direct Bill order channel displayed in the header and mapped to [OrderType].
enum DirectBillOrderChannel {
  takeaway('Takeaway', OrderType.takeaway),
  counter('Counter', OrderType.directCounter),
  delivery('Delivery', OrderType.takeaway);

  const DirectBillOrderChannel(this.label, this.billOrderType);

  final String label;
  final OrderType billOrderType;

  static DirectBillOrderChannel fromWire(String? value) {
    final normalized = (value ?? '').trim();
    return DirectBillOrderChannel.values.firstWhere(
      (e) => e.name == normalized || e.label.toLowerCase() == normalized.toLowerCase(),
      orElse: () => DirectBillOrderChannel.counter,
    );
  }
}

/// Parked in-progress counter/takeaway cart persisted in local SQLite (`held_bills`).
class HeldDirectBill {
  const HeldDirectBill({
    required this.id,
    required this.createdAt,
    required this.channel,
    required this.items,
    this.customerName = '',
    this.customerPhone = '',
    this.discountType = DiscountType.none,
    this.discountValue = 0,
    this.gstEnabled = true,
    this.notes = '',
  });

  final String id;
  final DateTime createdAt;
  final DirectBillOrderChannel channel;
  final List<OrderLineItem> items;
  final String customerName;
  final String customerPhone;
  final DiscountType discountType;
  final double discountValue;
  final bool gstEnabled;
  final String notes;

  int get itemCount => items.fold<int>(0, (sum, i) => sum + i.qty);

  double get subtotal {
    final raw = items.fold<double>(0, (sum, i) => sum + i.lineSubtotal);
    return double.parse(raw.toStringAsFixed(2));
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'createdAt': createdAt.toIso8601String(),
    'channel': channel.name,
    'items': items.map((i) => i.toJson()).toList(),
    'customerName': customerName,
    'customerPhone': customerPhone,
    'discountType': discountType.wireValue,
    'discountValue': discountValue,
    'gstEnabled': gstEnabled,
    'notes': notes,
  };

  factory HeldDirectBill.fromJson(Map<String, dynamic> json) {
    final itemsRaw = json['items'];
    return HeldDirectBill(
      id: (json['id'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      channel: DirectBillOrderChannel.fromWire(json['channel']?.toString()),
      items: itemsRaw is List
          ? itemsRaw
                .whereType<Map>()
                .map(
                  (m) => OrderLineItem.fromJson(Map<String, dynamic>.from(m)),
                )
                .toList()
          : const [],
      customerName: (json['customerName'] ?? '').toString(),
      customerPhone: (json['customerPhone'] ?? '').toString(),
      discountType: DiscountType.fromWire(json['discountType']?.toString()),
      discountValue: (json['discountValue'] as num?)?.toDouble() ?? 0,
      gstEnabled: json['gstEnabled'] as bool? ?? true,
      notes: (json['notes'] ?? '').toString(),
    );
  }
}
