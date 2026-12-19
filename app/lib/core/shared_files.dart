// «مشاركة» a supplier's PDF from WhatsApp into PharmaMarché (owner
// 2026-12-19, as in CAPHA): the phone keeps it in the app's Inbox (the
// iPhone's SceneDelegate); the app takes it when it opens or comes back, and
// the admin chooses the supplier: its list is read and published.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class SharedFiles {
  /// A PDF shared and not opened yet.
  static final pending = ValueNotifier<({String path, String name})?>(null);

  static Future<void> _last = Future.value();

  /// The newest PDF of the Inbox, moved apart (the Inbox emptied). One look
  /// at a time: the looks of a return never take the same file twice.
  static Future<void> look() => _last = _last.then((_) => _look());

  static Future<void> _look() async {
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final tmp = await getTemporaryDirectory();
      // Documents/Inbox (the SceneDelegate), and the iPhone's own tmp/<bundle>-Inbox
      final inboxes = [
        Directory('${docs.path}${Platform.pathSeparator}Inbox'),
        if (Platform.isIOS && tmp.existsSync()) ...tmp.listSync().whereType<Directory>().where((d) => d.path.endsWith('-Inbox')),
      ];
      final pdfs = [
        for (final inbox in inboxes)
          if (inbox.existsSync()) ...inbox.listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.pdf')),
      ]..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (pdfs.isEmpty) return;
      // the name as the phone wrote it, from the path (never decoded as a URL)
      final name = pdfs.first.path.split(Platform.pathSeparator).last;
      final to = '${tmp.path}${Platform.pathSeparator}shared-${DateTime.now().millisecondsSinceEpoch}.pdf';
      await pdfs.first.copy(to);
      for (final f in pdfs) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
      pending.value = (path: to, name: name);
    } catch (e) {
      debugPrint('shared pdf: $e');
    }
  }
}
