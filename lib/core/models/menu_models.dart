/// Dietary classification rendered via [PgVegIndicator].
enum DietaryType {
  veg('veg', 'Veg'),
  nonVeg('nonVeg', 'Non-Veg'),
  egg('egg', 'Egg');

  const DietaryType(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static DietaryType fromWire(String? value) {
    return DietaryType.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => DietaryType.veg,
    );
  }
}

/// Optional size/portion variant for a menu item (e.g., Half / Full, Regular / Large).
class MenuVariant {
  const MenuVariant({required this.name, required this.price});

  final String name;
  final double price;

  MenuVariant copyWith({String? name, double? price}) =>
      MenuVariant(name: name ?? this.name, price: price ?? this.price);

  Map<String, dynamic> toJson() => {'name': name, 'price': price};

  factory MenuVariant.fromJson(Map<String, dynamic> json) => MenuVariant(
    name: (json['name'] ?? '').toString(),
    price: (json['price'] as num?)?.toDouble() ?? 0,
  );
}

/// Optional extra/add-on modifier for a menu item (e.g., Extra Cheese +₹40).
class MenuAddOn {
  const MenuAddOn({required this.name, required this.price});

  final String name;
  final double price;

  MenuAddOn copyWith({String? name, double? price}) =>
      MenuAddOn(name: name ?? this.name, price: price ?? this.price);

  Map<String, dynamic> toJson() => {'name': name, 'price': price};

  factory MenuAddOn.fromJson(Map<String, dynamic> json) => MenuAddOn(
    name: (json['name'] ?? '').toString(),
    price: (json['price'] as num?)?.toDouble() ?? 0,
  );
}

/// Menu category grouping displayed in POS, Waiter, and Customer QR Web App.
class MenuCategory {
  const MenuCategory({
    required this.id,
    required this.name,
    this.sortOrder = 0,
    this.isActive = true,
  });

  final String id;
  final String name;
  final int sortOrder;
  final bool isActive;

  MenuCategory copyWith({
    String? id,
    String? name,
    int? sortOrder,
    bool? isActive,
  }) {
    return MenuCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      sortOrder: sortOrder ?? this.sortOrder,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sortOrder': sortOrder,
    'isActive': isActive,
  };

  factory MenuCategory.fromJson(Map<String, dynamic> json) => MenuCategory(
    id: (json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    sortOrder: ((json['sortOrder'] ?? json['sort_order']) as num?)?.toInt() ?? 0,
    isActive: (json['isActive'] ?? json['is_active']) as bool? ?? true,
  );
}

/// Sellable dish or beverage item stored in `menu.json`.
class MenuItem {
  const MenuItem({
    required this.id,
    required this.categoryId,
    required this.name,
    this.description = '',
    required this.price,
    this.gstPercent = 5.0,
    this.dietaryType = DietaryType.veg,
    this.variants = const [],
    this.addOns = const [],
    this.isAvailable = true,
    this.sku = '',
    this.prepTimeMinutes = 12,
    this.sortOrder = 0,
    this.isBestSeller = false,
  });

  final String id;
  final String categoryId;
  final String name;
  final String description;
  final double price;
  final double gstPercent;
  final DietaryType dietaryType;
  final List<MenuVariant> variants;
  final List<MenuAddOn> addOns;
  final bool isAvailable;
  final String sku;
  final int prepTimeMinutes;
  final int sortOrder;
  final bool isBestSeller;

  MenuItem copyWith({
    String? id,
    String? categoryId,
    String? name,
    String? description,
    double? price,
    double? gstPercent,
    DietaryType? dietaryType,
    List<MenuVariant>? variants,
    List<MenuAddOn>? addOns,
    bool? isAvailable,
    String? sku,
    int? prepTimeMinutes,
    int? sortOrder,
    bool? isBestSeller,
  }) {
    return MenuItem(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      name: name ?? this.name,
      description: description ?? this.description,
      price: price ?? this.price,
      gstPercent: gstPercent ?? this.gstPercent,
      dietaryType: dietaryType ?? this.dietaryType,
      variants: variants ?? this.variants,
      addOns: addOns ?? this.addOns,
      isAvailable: isAvailable ?? this.isAvailable,
      sku: sku ?? this.sku,
      prepTimeMinutes: prepTimeMinutes ?? this.prepTimeMinutes,
      sortOrder: sortOrder ?? this.sortOrder,
      isBestSeller: isBestSeller ?? this.isBestSeller,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'categoryId': categoryId,
    'name': name,
    'description': description,
    'price': price,
    'gstPercent': gstPercent,
    'dietaryType': dietaryType.wireValue,
    'variants': variants.map((v) => v.toJson()).toList(),
    'addOns': addOns.map((a) => a.toJson()).toList(),
    'isAvailable': isAvailable,
    'sku': sku,
    'prepTimeMinutes': prepTimeMinutes,
    'sortOrder': sortOrder,
    'isBestSeller': isBestSeller,
  };

  factory MenuItem.fromJson(Map<String, dynamic> json) {
    final variantsRaw = json['variants'];
    final addOnsRaw = json['addOns'] ?? json['add_ons'];
    return MenuItem(
      id: (json['id'] ?? '').toString(),
      categoryId: (json['categoryId'] ?? json['category_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      price: (json['price'] as num?)?.toDouble() ?? 0,
      gstPercent:
          ((json['gstPercent'] ?? json['gst_percent']) as num?)?.toDouble() ??
          5.0,
      dietaryType: DietaryType.fromWire(
        (json['dietaryType'] ?? json['dietary_type'])?.toString(),
      ),
      variants: variantsRaw is List
          ? variantsRaw
                .whereType<Map>()
                .map((m) => MenuVariant.fromJson(Map<String, dynamic>.from(m)))
                .toList()
          : const [],
      addOns: addOnsRaw is List
          ? addOnsRaw
                .whereType<Map>()
                .map((m) => MenuAddOn.fromJson(Map<String, dynamic>.from(m)))
                .toList()
          : const [],
      isAvailable:
          (json['isAvailable'] ?? json['is_available']) as bool? ?? true,
      sku: (json['sku'] ?? '').toString(),
      prepTimeMinutes:
          ((json['prepTimeMinutes'] ?? json['prep_time_minutes']) as num?)
              ?.toInt() ??
          12,
      sortOrder:
          ((json['sortOrder'] ?? json['sort_order']) as num?)?.toInt() ?? 0,
      isBestSeller:
          (json['isBestSeller'] ?? json['is_best_seller']) as bool? ?? false,
    );
  }
}
