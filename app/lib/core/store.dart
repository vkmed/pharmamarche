import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// What the app keeps on the phone, to open at once and to work without the
/// internet (owner 2026-12-19: «يعمل بدون النت»): one JSON file per name.
class Store {
  static Future<File> _file(String name) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}$name.json');
  }

  static Future<Object?> read(String name) async {
    try {
      final f = await _file(name);
      if (!f.existsSync()) return null;
      final text = await f.readAsString();
      return text.length > 200000 ? await compute(jsonDecode, text) : jsonDecode(text);
    } catch (e) {
      debugPrint('store read $name: $e');
      return null;
    }
  }

  static Future<void> write(String name, Object? value) async {
    try {
      final f = await _file(name);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(value), flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('store write $name: $e');
    }
  }

  static Future<void> clear() async {
    try {
      final dir = await getApplicationSupportDirectory();
      for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
        f.deleteSync();
      }
    } catch (_) {}
  }
}
