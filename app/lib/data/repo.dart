import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';

SupabaseClient get _db => Supabase.instance.client;

/// Every read and write of the database.
class Repo {
  static String? get uid => _db.auth.currentUser?.id;

  static Future<Profile?> profile() async {
    final id = uid;
    if (id == null) return null;
    final r = await _db.from('profiles').select().eq('id', id).maybeSingle();
    return r == null ? null : Profile.fromJson(r);
  }

  /// All the rows of a table (the server gives 1000 at a time).
  static Future<List<Map<String, dynamic>>> _all(String table, String columns) async {
    const page = 1000;
    final out = <Map<String, dynamic>>[];
    for (var from = 0; ; from += page) {
      final rows = await _db.from(table).select(columns).order('id').range(from, from + page - 1);
      out.addAll(rows);
      if (rows.length < page) return out;
    }
  }

  static Future<List<Supplier>> suppliers() async => [for (final r in await _db.from('suppliers').select().order('name')) Supplier.fromJson(r)];

  static Future<List<Product>> products() async => [for (final r in await _all('products', 'id,name')) Product(r['id'] as String, r['name'] as String)];

  static Future<List<Offer>> offers() async => [
    for (final r in await _all('offers', 'id,supplier_id,product_id,raw_name,price,is_new'))
      Offer(
        r['supplier_id'] as String,
        r['product_id'] as String,
        r['raw_name'] as String,
        (r['price'] as num?)?.toDouble(),
        isNew: r['is_new'] as bool? ?? false,
      ),
  ];

  /// Each supplier's last list.
  static Future<Map<String, PriceList>> lastLists() async {
    final rows = await _db.from('price_lists').select('supplier_id,file_name,line_count,uploaded_at').order('uploaded_at', ascending: false).limit(500);
    final out = <String, PriceList>{};
    for (final r in rows) {
      out.putIfAbsent(
        r['supplier_id'] as String,
        () => PriceList(
          r['supplier_id'] as String,
          r['file_name'] as String? ?? '',
          r['line_count'] as int? ?? 0,
          DateTime.parse(r['uploaded_at'] as String).toLocal(),
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------- preferences

  static Future<List<String>> supplierRank() async {
    final rows = await _db.from('supplier_prefs').select('supplier_id,rank').eq('pharmacy_id', uid!).order('rank');
    return [for (final r in rows) r['supplier_id'] as String];
  }

  static Future<void> saveSupplierRank(List<String> ids) async {
    await _db.from('supplier_prefs').delete().eq('pharmacy_id', uid!);
    if (ids.isEmpty) return;
    await _db.from('supplier_prefs').insert([
      for (final (i, id) in ids.indexed) {'pharmacy_id': uid, 'supplier_id': id, 'rank': i},
    ]);
  }

  static Future<Map<String, String>> productPrefs() async {
    final rows = await _db.from('product_prefs').select('product_id,supplier_id').eq('pharmacy_id', uid!);
    return {for (final r in rows) r['product_id'] as String: r['supplier_id'] as String};
  }

  static Future<void> setProductPref(String productId, String? supplierId) async {
    if (supplierId == null) {
      await _db.from('product_prefs').delete().eq('pharmacy_id', uid!).eq('product_id', productId);
    } else {
      await _db.from('product_prefs').upsert({'pharmacy_id': uid, 'product_id': productId, 'supplier_id': supplierId});
    }
  }

  // ---------------------------------------------------------------- orders

  /// Saves the order; its lines come back with their ids.
  static Future<String> createOrder(List<({String? supplierId, String productId, String name, double qty, double? price})> lines) async {
    final o = await _db.from('orders').insert({'pharmacy_id': uid}).select('id').single();
    final id = o['id'] as String;
    await _db.from('order_lines').insert([
      for (final l in lines) {'order_id': id, 'supplier_id': l.supplierId, 'product_id': l.productId, 'name': l.name, 'qty': l.qty, 'price': l.price},
    ]);
    return id;
  }

  static Future<void> markSent(String orderId, String? supplierId) async {
    var q = _db.from('order_lines').update({'sent_at': DateTime.now().toUtc().toIso8601String()}).eq('order_id', orderId);
    q = supplierId == null ? q.isFilter('supplier_id', null) : q.eq('supplier_id', supplierId);
    await q;
  }

  static Future<List<Map<String, dynamic>>> orders() async => await _db
      .from('orders')
      .select('id,created_at,order_lines(id,supplier_id,product_id,name,qty,price,sent_at)')
      .eq('pharmacy_id', uid!)
      .order('created_at', ascending: false)
      .limit(100);

  /// The orders of one month, for the report (suggestion 8).
  static Future<List<Map<String, dynamic>>> ordersBetween(DateTime from, DateTime to) async => await _db
      .from('orders')
      .select('id,created_at,order_lines(supplier_id,product_id,name,qty,price)')
      .eq('pharmacy_id', uid!)
      .gte('created_at', from.toUtc().toIso8601String())
      .lt('created_at', to.toUtc().toIso8601String())
      .order('created_at', ascending: false);

  static Future<void> deleteOrder(String id) => _db.from('orders').delete().eq('id', id);

  // ---------------------------------------------------------------- admin

  static Future<void> saveSupplier({String? id, required String name, required String whatsapp, required String city, bool active = true}) async {
    final row = {'name': name, 'whatsapp': whatsapp, 'city': city, 'active': active};
    if (id == null) {
      await _db.from('suppliers').insert(row);
    } else {
      await _db.from('suppliers').update(row).eq('id', id);
    }
  }

  /// A supplier's names already linked to a medicine.
  static Future<Map<String, String>> nameLinks(String supplierId) async {
    final rows = await _db.from('name_links').select('raw_key,product_id').eq('supplier_id', supplierId);
    return {for (final r in rows) r['raw_key'] as String: r['product_id'] as String};
  }

  static Future<void> publish(String supplierId, String fileName, List<Map<String, dynamic>> lines) =>
      _db.rpc('publish_price_list', params: {'p_supplier': supplierId, 'p_file': fileName, 'p_lines': lines});

  static Future<List<Profile>> accounts() async => [
    for (final r in await _db.from('profiles').select().order('created_at', ascending: false)) Profile.fromJson(r),
  ];

  static Future<void> setApproved(String id, bool v) => _db.from('profiles').update({'approved': v}).eq('id', id);

  static Future<void> renameProduct(String id, String name) => _db.from('products').update({'name': name}).eq('id', id);
}
