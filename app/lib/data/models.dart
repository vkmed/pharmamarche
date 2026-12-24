import '../core/supplier_file.dart' show Named;

class Profile {
  final String id, role, name, phone, city;
  final bool approved;

  /// Role supplier: the supplier it speaks for (owner 2026-12-20: suggestion 7).
  final String? supplierId;

  /// When the account was made (the admin's list of users, owner 2026-12-25).
  final DateTime? createdAt;
  const Profile({required this.id, required this.role, required this.name, required this.phone, required this.city, required this.approved, this.supplierId, this.createdAt});

  bool get isAdmin => role == 'admin' && approved;
  bool get isSupplier => role == 'supplier' && approved && supplierId != null;

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String,
    role: j['role'] as String? ?? 'pharmacy',
    name: j['name'] as String? ?? '',
    phone: j['phone'] as String? ?? '',
    city: j['city'] as String? ?? '',
    approved: j['approved'] as bool? ?? false,
    supplierId: j['supplier_id'] as String?,
    createdAt: DateTime.tryParse(j['created_at'] as String? ?? '')?.toLocal(),
  );
}

class Supplier {
  final String id, name, whatsapp, city;
  final bool active;
  const Supplier({required this.id, required this.name, required this.whatsapp, required this.city, required this.active});

  /// The name kept in its own direction inside Arabic text («GKDIS PHARMA+»
  /// did not become «+GKDIS PHARMA»).
  String get label => '\u2068$name\u2069';

  factory Supplier.fromJson(Map<String, dynamic> j) => Supplier(
    id: j['id'] as String,
    name: j['name'] as String,
    whatsapp: j['whatsapp'] as String? ?? '',
    city: j['city'] as String? ?? '',
    active: j['active'] as bool? ?? true,
  );
}

class Product implements Named {
  @override
  final String id;
  @override
  final String name;
  const Product(this.id, this.name);
}

/// A supplier has this medicine at this price (its last list).
class Offer {
  final String supplierId, productId, rawName;
  final double? price;

  /// Not in this supplier's list before its last one (owner 2026-12-19: «الأدوية الجديدة»).
  final bool isNew;

  /// Written by hand, outside the supplier's PDF (owner 2026-12-25).
  final bool manual;
  const Offer(this.supplierId, this.productId, this.rawName, this.price, {this.isNew = false, this.manual = false});
}

class PriceList {
  final String supplierId, fileName;
  final int lineCount;
  final DateTime uploadedAt;
  const PriceList(this.supplierId, this.fileName, this.lineCount, this.uploadedAt);
}
