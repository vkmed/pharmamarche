import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZLibDecoder, Inflate;

/// The text of a PDF, line by line (owner request 2026-10-29: a supplier's
/// price list). Enough for the lists the suppliers send (Word, ERP): object
/// streams, Flate, simple fonts (WinAnsi) and Type0 fonts with a ToUnicode
/// map. Each page's words are placed by their position, so two columns on one
/// line come out on that line, apart. (package:archive's zlib: phones and web alike.)
class PdfText {
  /// Every page, then its cells (words written together), top to bottom.
  static List<List<PdfCell>> cells(Uint8List bytes) => [for (final p in _Reader(bytes).pages()) _cells(p)];

  /// Every page, then its lines, top to bottom.
  static List<List<String>> pages(Uint8List bytes) => [for (final c in cells(bytes)) _lines(c)];

  /// All the lines of all the pages.
  static List<String> lines(Uint8List bytes) => [for (final p in pages(bytes)) ...p];

  /// Pieces at the same height and close together make a cell.
  static List<PdfCell> _cells(List<_Piece> pieces) {
    // rows first (a few points of difference: one row), then left to right
    // a word written twice on itself (a bold made by hand: «AMIFER COMP B/30+AMIFER COMP B/30+»): once
    final kept = <_Piece>[];
    for (final p in pieces) {
      if (kept.any((q) => q.text == p.text && (q.x - p.x).abs() < 2 && (q.y - p.y).abs() < 2)) continue;
      kept.add(p);
    }
    final rows = <List<_Piece>>[];
    for (final p in kept..sort((a, b) => b.y.compareTo(a.y))) {
      final row = rows.isEmpty ? null : rows.last;
      if (row != null && (row.fold<double>(0, (a, q) => a + q.y) / row.length - p.y).abs() <= p.size * 0.3) {
        row.add(p);
      } else {
        rows.add([p]);
      }
    }
    final out = <PdfCell>[];
    for (final row in rows) {
      row.sort((a, b) => a.x.compareTo(b.x));
      PdfCell? c;
      for (final p in row) {
        final gap = c == null ? 0.0 : p.x - c.end;
        // a new cell: a wide gap, or a smaller one after a number (a price, then the next column)
        if (c == null || gap > p.size * 1.1 || (gap > p.size * 0.55 && RegExp(r'\d$').hasMatch(c.text.trimRight()))) {
          c = PdfCell(p.x, p.y, p.end, p.size, p.text);
          out.add(c);
        } else {
          c.text += (gap > p.space * 0.5 && !c.text.endsWith(' ') && !p.text.startsWith(' ')) ? ' ${p.text}' : p.text;
          if (p.end > c.end) c.end = p.end;
        }
      }
    }
    for (final c in out) {
      c.text = c.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    out.removeWhere((c) => c.text.isEmpty);
    return out;
  }

  /// Cells on (about) the same height make a line, left to right.
  static List<String> _lines(List<PdfCell> cells) {
    final rows = <List<PdfCell>>[];
    double mid(List<PdfCell> r) => r.fold<double>(0, (a, c) => a + c.y) / r.length;
    for (final c in [...cells]..sort((a, b) => b.y.compareTo(a.y))) {
      final row = rows.isEmpty ? null : rows.last;
      if (row != null && (mid(row) - c.y).abs() <= c.size * 0.7) {
        row.add(c);
      } else {
        rows.add([c]);
      }
    }
    return [
      for (final row in rows) ([...row]..sort((a, b) => a.x.compareTo(b.x))).map((c) => c.text).join('   '),
    ];
  }
}

/// Words written together on a page: where (points, from the bottom left) and what.
class PdfCell {
  final double x, y, size;
  double end;
  String text;
  PdfCell(this.x, this.y, this.end, this.size, this.text);
}

// ===================================================================== objects

class _Ref {
  final int n;
  const _Ref(this.n);
}

class _Name {
  final String v;
  const _Name(this.v);
  @override
  bool operator ==(Object o) => o is _Name && o.v == v;
  @override
  int get hashCode => v.hashCode;
  @override
  String toString() => '/$v';
}

class _Op {
  final String v;
  const _Op(this.v);
}

class _Stream {
  final Map<String, Object?> dict;
  final Uint8List raw;
  const _Stream(this.dict, this.raw);
}

/// Tokens / objects of the PDF syntax (also used for content streams).
class _Lexer {
  final Uint8List b;
  int i;
  _Lexer(this.b, [this.i = 0]);

  static bool _ws(int c) => c == 0x20 || c == 0x0a || c == 0x0d || c == 0x09 || c == 0x0c || c == 0x00;
  static bool _delim(int c) => '()<>[]{}/%'.codeUnits.contains(c);

  void skip() {
    while (i < b.length) {
      final c = b[i];
      if (_ws(c)) {
        i++;
      } else if (c == 0x25) {
        while (i < b.length && b[i] != 0x0a && b[i] != 0x0d) {
          i++;
        }
      } else {
        break;
      }
    }
  }

  bool get done {
    skip();
    return i >= b.length;
  }

  String _word() {
    final s = i;
    while (i < b.length && !_ws(b[i]) && !_delim(b[i])) {
      i++;
    }
    return latin1.decode(b.sublist(s, i));
  }

  /// One object; an operator word as [_Op]; null at the end.
  Object? next() {
    skip();
    if (i >= b.length) return null;
    final c = b[i];
    if (c == 0x2f) {
      i++;
      final w = _word();
      return _Name(w.replaceAllMapped(RegExp(r'#([0-9a-fA-F]{2})'), (m) => String.fromCharCode(int.parse(m[1]!, radix: 16))));
    }
    if (c == 0x28) return _literal();
    if (c == 0x3c) {
      if (i + 1 < b.length && b[i + 1] == 0x3c) {
        i += 2;
        final d = <String, Object?>{};
        while (true) {
          skip();
          if (i + 1 < b.length && b[i] == 0x3e && b[i + 1] == 0x3e) {
            i += 2;
            break;
          }
          final k = next();
          if (k == null) break;
          if (k is! _Name) continue;
          d[k.v] = next();
        }
        return d;
      }
      i++;
      final s = i;
      while (i < b.length && b[i] != 0x3e) {
        i++;
      }
      var hex = latin1.decode(b.sublist(s, i)).replaceAll(RegExp(r'\s'), '');
      i++;
      if (hex.length.isOdd) hex += '0';
      return Uint8List.fromList([for (var k = 0; k < hex.length; k += 2) int.parse(hex.substring(k, k + 2), radix: 16)]);
    }
    if (c == 0x5b) {
      i++;
      final a = <Object?>[];
      while (true) {
        skip();
        if (i >= b.length) break;
        if (b[i] == 0x5d) {
          i++;
          break;
        }
        a.add(next());
      }
      return a;
    }
    if (c == 0x5d || c == 0x3e || c == 0x7b || c == 0x7d) {
      i++;
      return const _Op('');
    }
    final w = _word();
    if (w.isEmpty) {
      i++;
      return const _Op('');
    }
    final n = num.tryParse(w);
    if (n != null) {
      // «12 0 R»: a reference
      final save = i;
      skip();
      final s2 = i;
      final w2 = _word();
      if (int.tryParse(w2) != null) {
        skip();
        if (i < b.length && b[i] == 0x52 && (i + 1 >= b.length || _ws(b[i + 1]) || _delim(b[i + 1]))) {
          i++;
          return _Ref(n.toInt());
        }
      }
      i = s2 == save ? save : save;
      return n;
    }
    if (w == 'true') return true;
    if (w == 'false') return false;
    if (w == 'null') return null;
    return _Op(w);
  }

  Uint8List _literal() {
    i++;
    final out = <int>[];
    var depth = 1;
    while (i < b.length) {
      final c = b[i++];
      if (c == 0x5c) {
        if (i >= b.length) break;
        final e = b[i++];
        switch (e) {
          case 0x6e:
            out.add(0x0a);
          case 0x72:
            out.add(0x0d);
          case 0x74:
            out.add(0x09);
          case 0x62:
            out.add(0x08);
          case 0x66:
            out.add(0x0c);
          case 0x0d:
            if (i < b.length && b[i] == 0x0a) i++;
          case 0x0a:
            break;
          default:
            if (e >= 0x30 && e <= 0x37) {
              var v = e - 0x30;
              for (var k = 0; k < 2 && i < b.length && b[i] >= 0x30 && b[i] <= 0x37; k++) {
                v = v * 8 + b[i++] - 0x30;
              }
              out.add(v & 0xff);
            } else {
              out.add(e);
            }
        }
      } else if (c == 0x28) {
        depth++;
        out.add(c);
      } else if (c == 0x29) {
        if (--depth == 0) break;
        out.add(c);
      } else {
        out.add(c);
      }
    }
    return Uint8List.fromList(out);
  }
}

// ===================================================================== the file

class _Reader {
  final Uint8List b;
  final Map<int, Object?> _objs = {};

  _Reader(this.b) {
    _scan();
  }

  static int _find(Uint8List b, List<int> pat, int from) {
    outer:
    for (var i = from; i <= b.length - pat.length; i++) {
      for (var k = 0; k < pat.length; k++) {
        if (b[i + k] != pat[k]) continue outer;
      }
      return i;
    }
    return -1;
  }

  /// Every «n 0 obj … endobj», and the objects packed in object streams.
  void _scan() {
    final text = latin1.decode(b);
    final re = RegExp(r'(\d+)\s+(\d+)\s+obj\b');
    final streams = <_Stream>[];
    for (final m in re.allMatches(text)) {
      final n = int.parse(m[1]!);
      final lx = _Lexer(b, m.end);
      Object? v;
      try {
        v = lx.next();
      } catch (_) {
        continue;
      }
      lx.skip();
      if (v is Map<String, Object?> && lx.i + 6 <= b.length && latin1.decode(b.sublist(lx.i, lx.i + 6)) == 'stream') {
        var s = lx.i + 6;
        if (s < b.length && b[s] == 0x0d) s++;
        if (s < b.length && b[s] == 0x0a) s++;
        final len = v['Length'];
        var e = len is num && s + len.toInt() <= b.length ? s + len.toInt() : -1;
        if (e < 0 || _find(b, 'endstream'.codeUnits, e) - e > 4) {
          e = _find(b, 'endstream'.codeUnits, s);
          if (e < 0) continue;
          while (e > s && (b[e - 1] == 0x0a || b[e - 1] == 0x0d)) {
            e--;
          }
        }
        final st = _Stream(v, Uint8List.sublistView(b, s, e));
        _objs[n] = st;
        if ((v['Type'] as _Name?)?.v == 'ObjStm') streams.add(st);
      } else {
        _objs[n] = v;
      }
    }
    for (final st in streams) {
      try {
        final data = _decode(st);
        final count = (st.dict['N'] as num).toInt();
        final first = (st.dict['First'] as num).toInt();
        final head = _Lexer(data);
        final nums = <(int, int)>[];
        for (var k = 0; k < count; k++) {
          nums.add(((head.next() as num).toInt(), (head.next() as num).toInt()));
        }
        for (final (n, off) in nums) {
          _objs.putIfAbsent(n, () => _Lexer(data, first + off).next());
        }
      } catch (_) {}
    }
  }

  Object? get(Object? o) {
    var v = o;
    for (var k = 0; k < 20 && v is _Ref; k++) {
      v = _objs[v.n];
    }
    return v;
  }

  Map<String, Object?> dict(Object? o) {
    final v = get(o);
    if (v is Map<String, Object?>) return v;
    if (v is _Stream) return v.dict;
    return const {};
  }

  Uint8List _decode(_Stream s) {
    final f = get(s.dict['Filter']);
    final filters = f is List ? [for (final x in f) (get(x) as _Name).v] : (f is _Name ? [f.v] : const <String>[]);
    var data = s.raw;
    for (final name in filters) {
      if (name == 'FlateDecode') {
        try {
          data = Uint8List.fromList(const ZLibDecoder().decodeBytes(data));
        } catch (_) {
          data = Uint8List.fromList(Inflate(data.length > 2 ? data.sublist(2) : data).getBytes());
        }
      } else if (name == 'ASCII85Decode' || name == 'A85') {
        data = _ascii85(data); // ReportLab's lists (EUROMED, GC PHARMA): text as ASCII85 then Flate
      } else if (name == 'ASCIIHexDecode' || name == 'AHx') {
        data = _asciiHex(data);
      } else {
        return Uint8List(0); // images and the like: not text
      }
    }
    return data;
  }

  static Uint8List _ascii85(Uint8List b) {
    final out = BytesBuilder();
    final group = <int>[];
    var i = 0;
    if (b.length > 1 && b[0] == 0x3c && b[1] == 0x7e) i = 2; // «<~»
    for (; i < b.length; i++) {
      final c = b[i];
      if (c == 0x7e) break; // «~>»
      if (_Lexer._ws(c)) continue;
      if (c == 0x7a && group.isEmpty) {
        out.add(const [0, 0, 0, 0]); // «z»
        continue;
      }
      group.add(c - 33);
      if (group.length == 5) {
        var v = 0;
        for (final d in group) {
          v = v * 85 + d;
        }
        out.add([(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff]);
        group.clear();
      }
    }
    if (group.isNotEmpty) {
      final n = group.length;
      while (group.length < 5) {
        group.add(84);
      }
      var v = 0;
      for (final d in group) {
        v = v * 85 + d;
      }
      out.add([(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff].sublist(0, n - 1));
    }
    return out.toBytes();
  }

  static Uint8List _asciiHex(Uint8List b) {
    final hex = latin1.decode(b).replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    final h = hex.length.isOdd ? '${hex}0' : hex;
    return Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
  }

  Uint8List stream(Object? o) {
    final v = get(o);
    return v is _Stream ? _decode(v) : Uint8List(0);
  }

  // ------------------------------------------------------------ pages

  List<List<_Piece>> pages() {
    Map<String, Object?>? catalog;
    for (final v in _objs.values) {
      final d = v is Map<String, Object?> ? v : (v is _Stream ? v.dict : null);
      if (d != null && (d['Type'] as _Name?)?.v == 'Catalog') {
        catalog = d;
        break;
      }
    }
    final out = <List<_Piece>>[];
    if (catalog == null) return out;
    void walk(Object? node, Map<String, Object?>? res) {
      final d = dict(node);
      final r = d['Resources'] != null ? dict(d['Resources']) : res;
      final kids = get(d['Kids']);
      if (kids is List) {
        for (final k in kids) {
          walk(k, r);
        }
      } else if ((d['Type'] as _Name?)?.v == 'Page' || d.containsKey('Contents')) {
        out.add(_Page(this, d, r ?? const {}).pieces());
      }
    }

    walk(catalog['Pages'], null);
    return out;
  }
}

// ===================================================================== fonts

class _Font {
  final bool twoBytes;
  final Map<int, String> uni;
  final Map<int, double> widths;
  final double dflt;

  _Font(this.twoBytes, this.uni, this.widths, this.dflt);

  static const _win = {
    0x80: '€',
    0x82: '‚',
    0x83: 'ƒ',
    0x84: '„',
    0x85: '…',
    0x86: '†',
    0x87: '‡',
    0x88: 'ˆ',
    0x89: '‰',
    0x8a: 'Š',
    0x8b: '‹',
    0x8c: 'Œ',
    0x8e: 'Ž',
    0x91: '‘',
    0x92: '’',
    0x93: '“',
    0x94: '”',
    0x95: '•',
    0x96: '–',
    0x97: '—',
    0x98: '˜',
    0x99: '™',
    0x9a: 'š',
    0x9b: '›',
    0x9c: 'œ',
    0x9e: 'ž',
    0x9f: 'Ÿ',
  };

  factory _Font.of(_Reader r, Map<String, Object?> d) {
    final type0 = (d['Subtype'] as _Name?)?.v == 'Type0';
    final uni = <int, String>{};
    if (d['ToUnicode'] != null) _cmap(latin1.decode(r.stream(d['ToUnicode'])), uni);
    final widths = <int, double>{};
    var dflt = 500.0;
    if (type0) {
      final df = r.get(d['DescendantFonts']);
      final cid = r.dict(df is List && df.isNotEmpty ? df.first : null);
      dflt = (r.get(cid['DW']) as num?)?.toDouble() ?? 1000;
      final w = r.get(cid['W']);
      if (w is List) {
        var k = 0;
        while (k < w.length) {
          final a = (r.get(w[k]) as num).toInt();
          final x = r.get(w[k + 1]);
          if (x is List) {
            for (var j = 0; j < x.length; j++) {
              widths[a + j] = (r.get(x[j]) as num).toDouble();
            }
            k += 2;
          } else {
            final bEnd = (x as num).toInt();
            final v = (r.get(w[k + 2]) as num).toDouble();
            for (var c = a; c <= bEnd; c++) {
              widths[c] = v;
            }
            k += 3;
          }
        }
      }
    } else {
      final first = (r.get(d['FirstChar']) as num?)?.toInt() ?? 0;
      final w = r.get(d['Widths']);
      if (w is List) {
        for (var j = 0; j < w.length; j++) {
          widths[first + j] = (r.get(w[j]) as num).toDouble();
        }
      }
    }
    return _Font(type0, uni, widths, dflt);
  }

  static void _cmap(String s, Map<int, String> out) {
    int hex(String h) => int.parse(h, radix: 16);
    String str(String h) {
      final codes = <int>[for (var k = 0; k + 4 <= h.length; k += 4) hex(h.substring(k, k + 4))];
      return codes.isEmpty ? String.fromCharCode(hex(h)) : String.fromCharCodes(codes);
    }

    for (final blk in RegExp(r'beginbfchar([\s\S]*?)endbfchar').allMatches(s)) {
      for (final m in RegExp(r'<([0-9a-fA-F]+)>\s*<([0-9a-fA-F]*)>').allMatches(blk[1]!)) {
        out[hex(m[1]!)] = str(m[2]!);
      }
    }
    for (final blk in RegExp(r'beginbfrange([\s\S]*?)endbfrange').allMatches(s)) {
      for (final m in RegExp(r'<([0-9a-fA-F]+)>\s*<([0-9a-fA-F]+)>\s*(<[0-9a-fA-F]*>|\[[^\]]*\])').allMatches(blk[1]!)) {
        final a = hex(m[1]!), z = hex(m[2]!);
        final t = m[3]!;
        if (t.startsWith('[')) {
          final items = RegExp(r'<([0-9a-fA-F]*)>').allMatches(t).toList();
          for (var c = a; c <= z && c - a < items.length; c++) {
            out[c] = str(items[c - a][1]!);
          }
        } else {
          final base = t.substring(1, t.length - 1);
          final start = hex(base);
          for (var c = a; c <= z && c - a < 65536; c++) {
            out[c] = base.length <= 4 ? String.fromCharCode(start + c - a) : str(base);
          }
        }
      }
    }
  }

  /// The codes of [bytes], with their text.
  List<(int, String)> decode(Uint8List bytes) {
    final out = <(int, String)>[];
    if (twoBytes) {
      for (var k = 0; k + 1 < bytes.length; k += 2) {
        final c = (bytes[k] << 8) | bytes[k + 1];
        out.add((c, uni[c] ?? ''));
      }
    } else {
      for (final c in bytes) {
        out.add((c, uni[c] ?? _win[c] ?? String.fromCharCode(c)));
      }
    }
    return out;
  }

  double width(int code) => widths[code] ?? dflt;
}

// ===================================================================== a page

class _Piece {
  final double x, y, end, size;
  final double space; // the width of a space in its font (a word gap)
  final String text;
  const _Piece(this.x, this.y, this.end, this.size, this.text, this.space);
}

class _Page {
  final _Reader r;
  final Map<String, Object?> page;
  final Map<String, Object?> res;
  final Map<String, _Font?> _fonts = {};

  _Page(this.r, this.page, this.res);

  _Font? _font(String name) => _fonts.putIfAbsent(name, () {
    final d = r.dict(r.dict(res['Font'])[name]);
    return d.isEmpty ? null : _Font.of(r, d);
  });

  /// The code of the space in a two-byte font (its ToUnicode map), or -1.
  static int _spaceCid(_Font f) {
    for (final e in f.uni.entries) {
      if (e.value == ' ') return e.key;
    }
    return -1;
  }

  static List<double> _mul(List<double> a, List<double> b) => [
    a[0] * b[0] + a[1] * b[2],
    a[0] * b[1] + a[1] * b[3],
    a[2] * b[0] + a[3] * b[2],
    a[2] * b[1] + a[3] * b[3],
    a[4] * b[0] + a[5] * b[2] + b[4],
    a[4] * b[1] + a[5] * b[3] + b[5],
  ];

  List<_Piece> pieces() {
    final c = page['Contents'];
    final parts = r.get(c);
    final data = BytesBuilder();
    for (final p in parts is List ? parts : [c]) {
      data.add(r.stream(p));
      data.addByte(0x0a);
    }
    final pieces = <_Piece>[];
    final lx = _Lexer(data.toBytes());
    final args = <Object?>[];
    var ctm = <double>[1, 0, 0, 1, 0, 0];
    final stack = <List<double>>[];
    var tm = <double>[1, 0, 0, 1, 0, 0], tlm = <double>[1, 0, 0, 1, 0, 0];
    _Font? font;
    var size = 10.0, leading = 0.0, charSp = 0.0, wordSp = 0.0, hScale = 1.0;

    double n(Object? o) => (o is num) ? o.toDouble() : 0;
    // One Tj / TJ is one piece: where it starts is written in the file; its
    // letters' widths are only an estimate (their order must not depend on it).
    void show(List<Object?> parts) {
      final f = font;
      if (f == null) return;
      final m = _mul(tm, ctm);
      final scale = m[0].abs() > 0.0001 ? m[0].abs() : 1;
      final x = m[4], y = m[5];
      final sp = f.widths[f.twoBytes ? _spaceCid(f) : 32] ?? (f.dflt > 0 && f.dflt < 900 ? f.dflt : 280);
      final h = size * (m[3].abs() > 0.0001 ? m[3].abs() : 1);
      final buf = StringBuffer();
      var adv = 0.0, start = 0.0;
      void flush() {
        if (buf.isNotEmpty) pieces.add(_Piece(x + start * scale, y, x + adv * scale, h, buf.toString(), sp / 1000 * size * scale));
        buf.clear();
      }

      for (final e in parts) {
        if (e is Uint8List) {
          for (final (code, t) in f.decode(e)) {
            buf.write(t);
            adv += (f.width(code) / 1000 * size + charSp + (t == ' ' ? wordSp : 0)) * hScale;
          }
        } else if (e is num) {
          // a very wide move inside one TJ: the next column (CHIVA writes a whole row, both
          // columns, as one TJ: «… 190 KEMPHOR …»); a wide one: a word gap
          if (e < -1500 || (e < -600 && RegExp(r'\d\s*$').hasMatch(buf.toString()))) {
            flush();
            adv += -e / 1000 * size * hScale;
            start = adv;
            continue;
          }
          if (e < -250 && buf.isNotEmpty && !buf.toString().endsWith(' ')) buf.write(' ');
          adv += -e / 1000 * size * hScale;
        }
      }
      flush();
      tm = [tm[0], tm[1], tm[2], tm[3], tm[4] + adv * tm[0], tm[5] + adv * tm[1]];
    }

    while (true) {
      final t = lx.next();
      if (t == null && lx.done) break;
      if (t is! _Op) {
        args.add(t);
        continue;
      }
      switch (t.v) {
        case 'q':
          stack.add(ctm);
        case 'Q':
          if (stack.isNotEmpty) ctm = stack.removeLast();
        case 'cm':
          if (args.length >= 6) ctm = _mul([for (final a in args.sublist(args.length - 6)) n(a)], ctm);
        case 'BT':
          tm = [1, 0, 0, 1, 0, 0];
          tlm = tm;
        case 'Tf':
          if (args.length >= 2) {
            final fn = args[args.length - 2];
            font = fn is _Name ? _font(fn.v) : null;
            size = n(args.last);
          }
        case 'Tc':
          if (args.isNotEmpty) charSp = n(args.last);
        case 'Tw':
          if (args.isNotEmpty) wordSp = n(args.last);
        case 'Tz':
          if (args.isNotEmpty) hScale = n(args.last) / 100;
        case 'TL':
          if (args.isNotEmpty) leading = n(args.last);
        case 'Td':
        case 'TD':
          if (args.length >= 2) {
            final tx = n(args[args.length - 2]), ty = n(args.last);
            if (t.v == 'TD') leading = -ty;
            tlm = _mul([1, 0, 0, 1, tx, ty], tlm);
            tm = tlm;
          }
        case 'Tm':
          if (args.length >= 6) {
            tlm = [for (final a in args.sublist(args.length - 6)) n(a)];
            tm = tlm;
          }
        case 'T*':
          tlm = _mul([1, 0, 0, 1, 0, -leading], tlm);
          tm = tlm;
        case 'Tj':
          if (args.isNotEmpty && args.last is Uint8List) show([args.last]);
        case "'":
        case '"':
          tlm = _mul([1, 0, 0, 1, 0, -leading], tlm);
          tm = tlm;
          if (args.isNotEmpty && args.last is Uint8List) show([args.last]);
        case 'TJ':
          final a = args.isNotEmpty ? args.last : null;
          if (a is List) show(a);
        case 'BI':
          // an inline image: skip to «EI»
          final e = _Reader._find(lx.b, 'EI'.codeUnits, lx.i);
          lx.i = e < 0 ? lx.b.length : e + 2;
      }
      args.clear();
    }
    return pieces;
  }
}
