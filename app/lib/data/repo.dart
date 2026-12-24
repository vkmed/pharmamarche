import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/store.dart';
import 'models.dart';
import 'outbox.dart';

SupabaseClient get _db => Supabase.instance.client;

/// Every read and write of the database.
class Repo {
  static String? get uid => _db.auth.currentUser?.id;

  /// The account; an approved one kept on the phone opens the app at once
  /// (the server's is kept for the next time); without the internet, the kept one.
  static Future<Profile?> profile() async {
    final id = uid;
    if (id == null) return null;
    final kept = await Store.read('profile-$id');
    if (kept is Map<String, dynamic> && kept['approved'] == true) {
      unawaited(_db.from('profiles').select().eq('id', id).maybeSingle().then((r) => Store.write('profile-$id', r)).catchError((_) {}));
      return Profile.fromJson(kept);
    }
    try {
      final r = await _db.from('profiles').select().eq('id', id).maybeSingle().timeout(const Duration(seconds: 8));
      if (r != null) await Store.write('profile-$id', r);
      return r == null ? null : Profile.fromJson(r);
    } catch (e) {
      if (kept is Map<String, dynamic>) return Profile.fromJson(kept);
      rethrow;
    }
  }

  /// Everything the catalogue needs, in one go (one answer for the products
  /// and offers: owner 2026-12-19 «أحسه بطيئ»), as the server gives it: kept
  /// as such on the phone.
  static Future<Map<String, dynamic>> catalogRaw() async {
    final r = await Future.wait<Object?>([
      _db.from('suppliers').select().order('name'),
      _db.rpc('catalog_data'),
      _db.from('price_lists').select('supplier_id,file_name,line_count,uploaded_at').order('uploaded_at', ascending: false).limit(500),
      _db.from('supplier_prefs').select('supplier_id,rank').eq('pharmacy_id', uid!).order('rank'),
      _db.from('product_prefs').select('product_id,supplier_id').eq('pharmacy_id', uid!),
      orders(),
      _db.from('watches').select('product_id').eq('pharmacy_id', uid!),
      _db.from('shortages').select('product_id,qty').eq('pharmacy_id', uid!),
    ]).timeout(const Duration(seconds: 40));
    return {'suppliers': r[0], 'data': r[1], 'lists': r[2], 'rank': r[3], 'prefs': r[4], 'orders': r[5], 'watches': r[6], 'shortages': r[7]};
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

  /// A CAMEC favourite (owner 2026-12-20): told when a supplier brings it.
  static Future<void> setWatch(String productId, bool on) async {
    if (on) {
      await _db.from('watches').upsert({'pharmacy_id': uid, 'product_id': productId});
    } else {
      await _db.from('watches').delete().eq('pharmacy_id', uid!).eq('product_id', productId);
    }
  }

  /// The shortages list (owner 2026-12-20: suggestion 2): what ran out, ordered later.
  static Future<void> setShortage(String productId, double? qty) async {
    if (qty == null) {
      await _db.from('shortages').delete().eq('pharmacy_id', uid!).eq('product_id', productId);
    } else {
      await _db.from('shortages').upsert({'pharmacy_id': uid, 'product_id': productId, 'qty': qty});
    }
  }

  /// A search that found nothing: the admin sees what the suppliers lack.
  static Future<void> logMiss(String q) async {
    try {
      await _db.from('search_misses').insert({'pharmacy_id': uid, 'q': q});
    } catch (_) {}
  }

  // ---------------------------------------------------------------- the supplier's own account

  /// The orders sent to the supplier signed in.
  static Future<List<Map<String, dynamic>>> supplierInbox([int days = 30]) async =>
      ((await _db.rpc('supplier_inbox', params: {'p_days': days})) as List).cast<Map<String, dynamic>>();

  static Future<void> setOrderStatus(String orderId, String status) => _db.rpc('set_order_status', params: {'p_order': orderId, 'p_status': status});

  // ---------------------------------------------------------------- orders

  /// Saves the order; its lines come back with their ids.
  /// The order with its id and time made on the phone (it can be made
  /// without the internet, and saved later: Outbox); saved twice, it stays one.
  static Future<void> createOrder(String id, DateTime at, List<Map<String, dynamic>> lines) =>
      _db.rpc('save_order', params: {'p_id': id, 'p_at': at.toUtc().toIso8601String(), 'p_lines': lines}).timeout(const Duration(seconds: 15));

  static Future<void> markSent(String orderId, String? supplierId, [DateTime? at]) async {
    var q = _db.from('order_lines').update({'sent_at': (at ?? DateTime.now()).toUtc().toIso8601String()}).eq('order_id', orderId);
    q = supplierId == null ? q.isFilter('supplier_id', null) : q.eq('supplier_id', supplierId);
    await q.timeout(const Duration(seconds: 15));
  }

  static Future<List<Map<String, dynamic>>> orders() async => await _db
      .from('orders')
      .select('id,created_at,order_lines(id,supplier_id,product_id,name,qty,price,sent_at,status,status_at)')
      .eq('pharmacy_id', uid!)
      .order('created_at', ascending: false)
      .limit(100);

  /// «طلبياتي»: the ones not saved yet first, then the server's; without the
  /// internet, the copy kept on the phone.
  static Future<List<Map<String, dynamic>>> myOrders() async {
    final name = 'orders-$uid';
    List<Map<String, dynamic>> saved;
    try {
      saved = await orders().timeout(const Duration(seconds: 12));
      await Store.write(name, saved);
    } catch (e) {
      final kept = await Store.read(name);
      if (kept is! List) rethrow;
      saved = kept.cast<Map<String, dynamic>>();
    }
    final pending = await Outbox.pendingOrders();
    final ids = {for (final o in saved) o['id']};
    return [
      for (final o in pending)
        if (!ids.contains(o['id'])) o,
      ...saved,
    ];
  }

  /// The orders of one month, for the report (suggestion 8).
  static Future<List<Map<String, dynamic>>> ordersBetween(DateTime from, DateTime to) async {
    try {
      return await _ordersBetween(from, to).timeout(const Duration(seconds: 12));
    } catch (_) {
      // without the internet: the last 100 kept on the phone
      return [
        for (final o in await myOrders())
          if (!DateTime.parse(o['created_at'] as String).toLocal().isBefore(from) && DateTime.parse(o['created_at'] as String).toLocal().isBefore(to)) o,
      ];
    }
  }

  static Future<List<Map<String, dynamic>>> _ordersBetween(DateTime from, DateTime to) async => await _db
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

  /// Each account's orders (the admin sees them all): how many, the last one.
  static Future<Map<String, ({int count, DateTime last})>> orderActivity() async {
    final out = <String, ({int count, DateTime last})>{};
    for (final r in await _all('orders', 'id,pharmacy_id,created_at')) {
      final id = r['pharmacy_id'] as String?;
      final at = DateTime.tryParse(r['created_at'] as String? ?? '')?.toLocal();
      if (id == null || at == null) continue;
      final was = out[id];
      out[id] = (count: (was?.count ?? 0) + 1, last: was == null || at.isAfter(was.last) ? at : was.last);
    }
    return out;
  }

  /// A medicine the supplier has outside its PDF, written by hand (owner
  /// 2026-12-25): an existing one ([productId]) or a new name.
  static Future<void> addManualOffer(String supplierId, {String? productId, required String name, double? price}) =>
      _db.rpc('add_manual_offer', params: {'p_supplier': supplierId, 'p_product': productId, 'p_name': name, 'p_price': price});

  /// The same medicine under two names: all of [dup] goes to [keep] (admin).
  static Future<void> mergeProducts(String keep, String dup) => _db.rpc('admin_merge_product', params: {'p_keep': keep, 'p_dup': dup});

  static Future<void> removeManualOffer(String supplierId, String productId) =>
      _db.rpc('remove_manual_offer', params: {'p_supplier': supplierId, 'p_product': productId});

  /// A new password for an account that forgot its own (owner 2026-12-20).
  static Future<void> setPassword(String id, String password) => _db.rpc('admin_set_password', params: {'p_user': id, 'p_password': password});

  /// A pharmacy, or a supplier's account (the supplier it speaks for).
  static Future<void> setRole(String id, String role, String? supplierId) =>
      _db.from('profiles').update({'role': role, 'supplier_id': supplierId}).eq('id', id);

  /// The admin's figures (suggestion 9).
  static Future<Map<String, dynamic>> adminStats(int days) async => (await _db.rpc('admin_stats', params: {'p_days': days})) as Map<String, dynamic>;

  static Future<void> setApproved(String id, bool v) => _db.from('profiles').update({'approved': v}).eq('id', id);

  static Future<void> renameProduct(String id, String name) => _db.from('products').update({'name': name}).eq('id', id);
}
