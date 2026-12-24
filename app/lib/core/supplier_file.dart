import 'dart:typed_data';

import 'pdf_text.dart';

/// A supplier's price list (PDF) read line by line: a name and its price.
/// The same reader as CAPHA's «ملف مورد».
class SupplierLine {
  final String name;
  final double? price;
  const SupplierLine(this.name, this.price);
}

class SupplierFile {
  static final _skip = RegExp(
    r'^(d[ée]signation|prix|tél|tel\b|whatsapp|page\b|p a g e|p\s*ag\s*e\b|arrivage|facturation|edit[ée]|total|listing|bp\s*:|e-mail|commandes|codes|bankily|masri|sedad|bimbank|stock|disponible|euromed\b.*\b(listing|facturation))',
    caseSensitive: false,
  );

  /// A price alone in its cell: «737», «83,2», «25,36», «1.250,50», «3 600.00».
  static final _priceOnly = RegExp(r'^\d{1,3}(?:\.\d{3})+(?:,\d{1,3})?$|^\d{1,3}(?: \d{3})+(?:[.,]\d{1,3})?$|^\d{1,7}(?:[.,]\d{1,3})?$');

  /// A price at the end of a cell, not a dose or a pack («10MG», «B/30»,
  /// «5*4.5», «0.25 MG» stay in the name).
  static final _priceAtEnd = RegExp(r'^(.*[A-Za-z)*\-.+%].*?)\s+(\d{1,7}(?:[.,]\d{1,3})?)$');

  /// Inside one cell, «… 243.16 CEFOTAXIME …»: a price with two decimals
  /// then a new name (not a dose: «0.25 CP», «2.50 %»).
  /// A cell that starts with a price, then the next name (CHIVA: «86,7 AMAREL 1MG …»,
  /// «190 KEMPHOR …»): the price closes the name before.
  static final _leading = RegExp(
    r'^(\d{1,7}[.,]\d{1,2}|\d{2,7})\s+(?!(?:MG|ML|G|GR|MCG|UI|IU|CP|CPR|COMP|SP|GTT|GTTE|SUPPO|INJ|AMP|CM|MM|M|L|KG|ANS|MOIS|DOSES?|SACH|ST|%)\b)(?=[A-Za-z]{3})',
    caseSensitive: false,
  );

  static final _inner = RegExp(
    r'(^|\s)(\d{1,7}[.,]\d{2})\s+(?!(?:MG|ML|G|MCG|UI|CP|CPR|COMP|SP|GTT|SUPPO|INJ|AMP|IU|%)\b|%)(?=[A-Za-z(])',
    caseSensitive: false,
  );

  static double? _num(String t) {
    var v = t.replaceAll(' ', '');
    // «1.250,50» / «1.250» (thousands) but «12.50» (decimals)
    if (RegExp(r'^\d{1,3}(\.\d{3})+(,\d+)?$').hasMatch(v) && (v.contains(',') || v.length > 5)) v = v.replaceAll('.', '');
    return double.tryParse(v.replaceAll(',', '.'));
  }

  /// The lines of the list. The suppliers write them in many ways: a price
  /// in its own column or after the name, whole («737») or with decimals
  /// («83,2», «25,36»), two columns on one line, a name on two lines.
  static List<SupplierLine> read(List<List<String>> pages) {
    final out = <SupplierLine>[];
    for (final lines in pages) {
      var pending = ''; // a name waiting for its price
      for (final l in lines) {
        // the marks around a price or a name («++», «+», «..», «*», «-») say nothing
        // a price stuck to the marks before it (ESMV: «… ADULT ++137.10», «… 4%35.00 ABAISSE …»)
        final l1 = l
            .replaceAllMapped(RegExp(r'([+*]|%)(\d{1,7}[.,]\d{1,3})(?=\s|$)'), (m) => '${m[1]} ${m[2]}')
            // «… NO FLAP138.00 BIOTIC …», «… (WHITE)180.00 …», «… ++40.77COTRI…»: two decimals stuck to words
            .replaceAllMapped(RegExp(r'([A-Za-z)])(\d{1,6}\.\d{2})(?=\s|$)'), (m) => '${m[1]} ${m[2]}')
            .replaceAllMapped(RegExp(r'(\s\d{1,6}\.\d{2})(?=[A-Z]{3})'), (m) => '${m[1]}   ');
        final cells = [
          for (final c0 in l1.split(RegExp(r'\s{3,}')))
            for (final c in c0.replaceAllMapped(_inner, (m) => '${m[1]}${m[2]}\u0001').replaceAllMapped(_leading, (m) => '${m[1]}\u0001').split('\u0001'))
              if (c.replaceAll(RegExp(r'^[\s+.*\-]+|[\s+.*\-]+$'), '') case final t when t.isNotEmpty) t,
        ];
        for (var k = 0; k < cells.length; k++) {
          final c = cells[k];
          if (_priceOnly.hasMatch(c)) {
            if (pending.isNotEmpty) _add(out, pending, c);
            pending = '';
            continue;
          }
          if (_skip.hasMatch(c) || !RegExp('[A-Za-z]{2}').hasMatch(c)) {
            // a heading, a phone line… («125 ML» goes on with the name above)
            if (pending.isNotEmpty && RegExp(r'^\d').hasMatch(c) && !RegExp('[:@]').hasMatch(c)) {
              pending = '$pending $c';
            } else if (RegExp('[A-Za-z]').hasMatch(c) || c.contains(':')) {
              pending = '';
            }
            continue;
          }
          final nextIsPrice = k + 1 < cells.length && _priceOnly.hasMatch(cells[k + 1]);
          final m = nextIsPrice ? null : _priceAtEnd.firstMatch(c);
          final name = m == null ? c : m[1]!.trim();
          // the name goes on from the cell (or line) before: «… POMD   VOLDA 25,36», «… 10 %» / «125 ML»
          final joined = pending.isNotEmpty && (k > 0 || RegExp(r'^[\da-z(]').hasMatch(name)) ? '$pending $name' : name;
          if (m != null) {
            _add(out, joined, m[2]!);
            pending = '';
          } else {
            pending = joined;
          }
        }
      }
    }
    return out;
  }

  static void _add(List<SupplierLine> out, String name, String priceText) {
    final n = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    final p = _num(priceText);
    if (p == null || p <= 0 || p >= 1000000) return;
    if (n.length < 3 || !RegExp('[A-Za-z]{2}').hasMatch(n) || _skip.hasMatch(n) || RegExp('[@:°]').hasMatch(n)) return;
    // a date or a price level, not a medicine
    if (RegExp(
          r'\b(JANVIER|F[EÉ]VRIER|MARS|AVRIL|MAI|JUIN|JUILLET|AO[UÛ]T|SEPTEMBRE|OCTOBRE|NOVEMBRE|D[EÉ]CEMBRE|PALIER)\b',
          caseSensitive: false,
        ).hasMatch(n) &&
        n.split(' ').length <= 3) {
      return;
    }
    out.add(SupplierLine(n, p));
  }

  static List<SupplierLine> readPdf(List<int> bytes) => read(PdfText.pages(bytes is Uint8List ? bytes : Uint8List.fromList(bytes)));

  static String key(String name) => name.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]+'), ' ').trim();
}

// ===================================================================== matching

/// What a name says: its words, dose numbers, form, pack size.
class _Sig {
  final List<String> words;
  final Set<String> nums, pack, extra, vol, labs;
  final String? form;
  final bool compound;

  /// «333333BETADINE ROUGE LABODINE»: digits stuck before the name mark a
  /// substitute (owner 2026-12-19): LABODINE in place of BETADINE, another
  /// product at another price.
  final bool substitute;
  const _Sig(this.words, this.nums, this.form, this.extra, this.compound, this.pack, this.vol, this.labs, [this.substitute = false]);

  /// Laboratories (owner 2026-12-19: «SHEFA, AURA, BASI are labs»): one
  /// medicine from two labs is two products.
  static const labNames = {
    'AURA',
    'DENK',
    'BASI',
    'SHEFA',
    'SHIFA',
    'PHILCO',
    'COOPER',
    'AJANTA',
    'SYNMEX',
    'SYNEMEX',
    'SQUAR',
    'GH',
    'CREAT',
    'UPSA',
    'ROCHE',
    'DICLOLAB',
    'LINGOLAB',
    'LIDONI',
    'GOTTLAND',
    'ZHEJIANG',
    'SUMBOW',
    'CAVAILLE',
    'SANDOZ',
    'BIOGARAN',
    'MYLAN',
    'TEVA',
    'ZENTIVA',
    'ARROW',
    'WINTHROP',
    'SAIPH',
    'MEDIS',
    'UNIMED',
    'SIPHAT',
    'ADWYA',
    'HIKMA',
    'SOTHEMA',
    'GALENICA',
    'LAPROPHAN',
    'MAPHAR',
    'BOTTU',
    'SPIMACO',
    'JULPHAR',
    'CIPLA',
    'ZYDUS',
    'ACCORD',
    'AUROBINDO',
    'CRISTERS',
    'ALMUS',
    'RATIOPHARM',
    'ACTAVIS',
    'KRKA',
    'EGIS',
    'POLPHARMA',
    'SAIDAL',
    'BIOPHARM',
    'MERINAL',
    'PHARMAL',
    'TARIAK',
    'TERIAK',
    'MACLEODS',
    'GETZ',
    'EIPICO',
    'AMOUN',
    'PHARCO',
    'MINAPHARM',
    'SEDICO',
    'PHARMA5',
    // owner 2026-12-20: «نعم أضف المختبرات»
    'NORMON',
    'EXPHAR',
    'FERRER',
    'FRILAB',
    'FRATER',
    'RAZES',
    'DAFRA',
  };

  /// Each pharmaceutical form and the ways the suppliers write it (owner
  /// 2026-12-18: «ST = sachet, CP = comprimé, AB = ampoule, INJ = injection»).
  static const _forms = {
    'liquid': {'SIROP', 'SIRP', 'SP', 'SUSP', 'SUSPENSION', 'SOL', 'SOLUTION', 'BUV', 'SIR', 'SYR', 'ELIXIR', 'EMULSION', 'SUPS', 'SUS', 'SOLU'},
    'solid': {
      'CP',
      'CPR',
      'CPS',
      'COMP',
      'COMPRIME',
      'COMPRIMES',
      'CPRS',
      'TAB',
      'TABS',
      'TABLET',
      'TABLETS',
      'GELULE',
      'GELULES',
      'GLE',
      'GLES',
      'GELU',
      'GELUL',
      'GELLULES',
      'LULES',
      'COMPRIM',
      'CAPS',
      'CAPSUL',
      'CMP',
      'CAPSULE',
      'CAPSULES',
      'CAP',
      'DRAGEE',
      'DRAGEES',
      'LYOC',
      'ORODISP',
    },
    'effervescent': {'EFF', 'EFFE', 'EFFERVESCENT', 'EFFERV'},
    'suppo': {'SUPPO', 'SUPPOS', 'SUPOO', 'SUPP', 'SUP', 'SUPPOSITOIRE', 'SUPPOSITOIRES'},
    'drops': {'GT', 'GTES', 'GTT', 'GTTS', 'GTTE', 'GTTES', 'GOUTTE', 'GOUTTES', 'GOTTE', 'GOUTT', 'COLL', 'COLLYRE', 'COLLYR', 'COLLY', 'CY', 'AURIC'},
    'inj': {'INJ', 'INJECTABLE', 'INJECT', 'AMP', 'AMPOULE', 'AMPOULES', 'AB', 'AMPS', 'IV', 'IM', 'SC', 'ING', 'PERF', 'PERFUSION'},
    'topical': {'CREME', 'CREM', 'CREAM', 'CREAME', 'CR', 'POM', 'POMMADE', 'POMD', 'PDE', 'PMD', 'LOTION', 'BAUME', 'SAVON', 'RUB', 'POT'},
    // «GEL»: a gélule as often as a gel (owner's lists): either, never a syrup or an injection
    'gel': {'GEL'},
    'sachet': {'SACH', 'SACHET', 'SACHETS', 'SCHT', 'SCHTS', 'SCH', 'SCHET', 'ST', 'SAC', 'SACHT', 'SACHTS', 'SACHE', 'STICK', 'STICKS'},
    'spray': {'SPRAY', 'SPR', 'SPRY', 'PULV', 'NASAL', 'NAS', 'AEROSOL', 'INHAL', 'INHALATEUR'},
    'ovule': {'OVULE', 'OVULES', 'OVUL', 'OVIL', 'OV'},
  };

  /// The form in Arabic (the admin sees why two names differ).
  static const formNames = {
    'liquid': 'شراب',
    'solid': 'حبوب',
    'effervescent': 'فوار',
    'suppo': 'تحاميل',
    'drops': 'قطرات',
    'inj': 'حقن',
    'topical': 'مرهم/كريم',
    'sachet': 'ساشيه',
    'spray': 'بخاخ',
    'ovule': 'بيوض',
    'gel': 'جل/كبسولات',
  };
  static final _formOf = {
    for (final e in _forms.entries)
      for (final w in e.value) w: e.key,
  };

  /// One word, the suppliers' ways of writing it.
  static const _alias = {
    // labs written short (owner 2026-12-20: DENK, AURA, PHILCO, CREAT are labs)
    'CRE': 'CREAT',
    'CREA': 'CREAT',
    'SQUARE': 'SQUAR',
    'NRSS': 'NOURRISSON',
    'NOUR': 'NOURRISSON',
    'NOURS': 'NOURRISSON',
    'NOURSS': 'NOURRISSON',
    'NOURR': 'NOURRISSON',
    'NOUSS': 'NOURRISSON',
    'AD': 'ADULTE',
    'ADULT': 'ADULTE',
    'ADLT': 'ADULTE',
    'ENF': 'ENFANT',
    'ENFT': 'ENFANT',
    'EFFER': 'EFF',
    'EFFV': 'EFF',
    'EFFERVESCENTS': 'EFF',
    'PDR': 'POUDRE',
    'PDRE': 'POUDRE',
    'PATTE': 'PATE',
    'PAT': 'PATE',
    'BROSS': 'BROSSE',
    'PAST': 'PASTILLE',
    'PASTILL': 'PASTILLE',
    'PASTILLES': 'PASTILLE',
    'OPHT': 'COLLYRE',
    'PHT': 'COLLYRE',
    'DISP': 'DISPERSIBLE',
    'DISPERS': 'DISPERSIBLE',
    // a laboratory written short (SQR is SQUAR, never a syrup: «ALMEX … 400MG SQR»)
    'SQR': 'SQUAR',
    'GOTTL': 'GOTTLAND',
    'GOTTLA': 'GOTTLAND',
    'GOTLAND': 'GOTTLAND',
    'PED': 'ENFANT',
    'PEDIATRIQUE': 'ENFANT',
    'RET': 'RETARD',
  };
  static const _strength = {'FORTE', 'FORT', 'JUNIOR', 'ADULTE', 'ENFANT', 'NOURRISSON', 'PLUS', 'LP', 'SR', 'XR', 'RETARD', 'CHRONO', 'DS'};
  static final _noise = {
    'FR',
    'B',
    'BT',
    'BTE',
    'MG',
    'ML',
    'G',
    'FL',
    'PL',
    'PQ',
    'BD',
    'JO',
    'PT',
    'DE',
    'LA',
    'LE',
    'ET',
    'EN',
    'AU',
    'IND',
    'CH',
    'AUR',
    'UK',
    'TUBE',
    'X',
    'KH',
    'TN',
    'ES',
    'MR',
    'BE',
    'DK',
    'MED',
    'BLISS',
    'BOITE',
    'BL',
    'PLQ',
    'PLAQ',
    'FLACON',
    'UNITE',
    'MCG',
    'UI',
    'L',
    'MM',
    ..._strength,
    for (final f in _forms.values) ...f,
  };

  factory _Sig.of(String name) {
    var s = name.toUpperCase();
    final sub = RegExp(r'^\s*\d{2,}(?=[A-Z])').firstMatch(s);
    if (sub != null) s = s.substring(sub.end);
    // «(MENIDEX)» another name, dropped; «(JANUMET 50MG / 500MG)» the doses,
    // kept (owner 2026-12-19: 50/500 is never 50/1000)
    s = s.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAllMapped(RegExp(r'\(([^)]*)\)'), (m) => RegExp(r'\d').hasMatch(m[1]!) ? ' ${m[1]} ' : ' ');
    // box counts: B/30, BT 15, PL 10 (not «B 10/5», a dose)
    // and «CP/6», «GEL /30», «SACH/15», «B30», «CP/10X10» (not «MG/5ML», a dose)
    final packRe = RegExp(
      r'(?:\b(?:B\s*/|B(?!12\b)(?=\d{2})|BTE?\s*/?|PL\s*/?|PQ\s*/?)|\b((?!(?:MG|MCG|UI|G|ML|L)\b)[A-Z]{2,})\s*/)\s*(\d+)(?:\s*[X*]\s*\d+)?\b(?!\s*/\s*\d)(?!\s*(?:MG|MCG|ML|UI|G|%))',
    );
    final pack = {for (final m in packRe.allMatches(s)) m[2]!};
    s = s.replaceAllMapped(packRe, (m) => ' ${m[1] ?? ''} '); // «EFF/40»: the form stays
    s = s.replaceAll(RegExp(r'\b\d{6,}\b'), ' ');
    s = s.replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}.${m[2]}');
    s = s.replaceAllMapped(RegExp(r'(\d+)MG(\d+)\b'), (m) => '${m[1]}.${m[2]} MG'); // «1MG5» = 1.5 MG
    s = s.replaceAllMapped(RegExp(r'(?<![.\d])\b0+(\d)'), (m) => m[1]!); // «025 MG» = 25 MG
    // one dose written two ways: «1G» = «1000MG», «0.5 G» = «500 MG»
    s = s.replaceAllMapped(RegExp(r'(\d+(?:\.\d+)?)\s*G(?:R|RAMMES?)?\b'), (m) {
      final mg = double.parse(m[1]!) * 1000;
      return '${mg == mg.roundToDouble() ? mg.toInt() : mg} MG';
    });
    // a volume (125ML, F/10ML) says which bottle, not which dose
    final volRe = RegExp(r'(\d+(?:\.\d+)?)\s*ML\b');
    final vol = {for (final m in volRe.allMatches(s)) m[1]!};
    s = s.replaceAll(volRe, ' ');
    s = s.replaceAll('PHARMA5', 'PHARMAV');
    // «BAIN DE BOUCHE», «BAIN BCHE», «BAIN B.» are all «BB»
    s = s.replaceAll(RegExp(r'\bBAIN\s+(?:DE\s+)?B(?:OUCHE?|CHE)?\b\.?'), ' BB ');
    final toks = [
      for (final m in RegExp(r'[A-Z]+|\d+(?:\.\d+)?').allMatches(s))
        if (m[0] == 'PHARMAV') 'PHARMA5' else _alias[m[0]] ?? m[0]!,
    ];
    String? form;
    for (final t in toks) {
      if (_formOf[t] != null) {
        form = _formOf[t];
        break;
      }
    }
    // «CP EFF»: an effervescent tablet, not a tablet; «SUS … SACH»: sachets; «SUS INJ»: an injection
    for (final f in const ['sachet', 'effervescent']) {
      if (toks.any((t) => _formOf[t] == f)) form = f;
    }
    if (toks.any(const {'INJ', 'INJECTABLE', 'INJECT'}.contains)) form = 'inj'; // not «SOL SC» (a scrub)
    return _Sig(
      [
        for (final t in toks)
          if (!_isNum(t) && !_noise.contains(t) && !labNames.contains(t) && t.length > 1) t,
      ],
      {
        for (final t in toks)
          if (_isNum(t)) t,
      },
      form,
      {
        for (final t in toks)
          if (_strength.contains(t)) t,
      },
      // two doses together: «500/125», «1G/125MG», «500 MG/62.5 MG»
      RegExp(r'\d\s*(?:MG|ML|MCG|UI|G|%)?\s*/\s*\d').hasMatch(s),
      pack,
      vol,
      {
        for (final t in toks)
          if (labNames.contains(t)) t,
      },
      sub != null,
    );
  }

  static bool _isNum(String t) => t.codeUnitAt(0) >= 0x30 && t.codeUnitAt(0) <= 0x39;

  Set<String> get keys => {
    if (words.isNotEmpty) words.first,
    if (words.length > 1) words[0] + words[1],
    // a substitute is found by its own name too («LABODINE»)
    if (substitute) ...words.skip(1),
  };
}

/// Anything with an id and a name (a medicine of the catalogue).
abstract class Named {
  String get id;
  String get name;
}

class NameMatcher<T extends Named> {
  final List<(T, _Sig)> _meds;
  final Map<String, List<(T, _Sig)>> _index = {};

  NameMatcher(List<T> meds) : _meds = [for (final m in meds) (m, _Sig.of(m.name))] {
    for (final e in _meds) {
      for (final k in e.$2.keys) {
        _index.putIfAbsent(k, () => []).add(e);
      }
    }
  }

  T? byId(String id) {
    for (final e in _meds) {
      if (e.$1.id == id) return e.$1;
    }
    return null;
  }

  List<T> search(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return const [];
    return [
      for (final e in _meds)
        if (e.$1.name.toLowerCase().contains(t)) e.$1,
    ].take(40).toList();
  }

  /// Can [s] and [ms] be the same medicine? Same form, same strength word,
  /// the same doses.
  static bool _fits(_Sig s, _Sig ms, {bool words = true}) {
    final shared = s.words.toSet().intersection(ms.words.toSet());
    if (shared.isEmpty) return false;
    // two labs: two products («AMLODIPINE SHEFA» ≠ «AMLODIPINE AURA»)
    if (s.labs.isNotEmpty && ms.labs.isNotEmpty && !s.labs.any(ms.labs.contains)) return false;
    // each name's first word is in the other («AMLION … AMLODIPINE» is a brand, not «AMLODIPINE SHEFA»)
    // a substitute: the other has all its words but the original's («… ROUGE LABODINE», not «BETADINE ROUGE»)
    if (s.substitute != ms.substitute) {
      final (sub, other) = s.substitute ? (s, ms) : (ms, s);
      if (sub.words.length < 2 || !sub.words.skip(1).every(other.words.contains)) return false;
    } else if (!ms.words.contains(s.words.first) || !s.words.contains(ms.words.first)) {
      return false;
    }
    // a dose on one side only: the other's name must be all in it («Amoxi SANDOZ» ≠ «AMOXI CLAV 500/125»)
    if (s.nums.isNotEmpty && ms.nums.isEmpty && !ms.words.toSet().every(s.words.contains)) return false;
    if (ms.nums.isNotEmpty && s.nums.isEmpty && !s.words.toSet().every(ms.words.contains)) return false;
    if (shared.length == 1 && shared.first.length <= 4 && s.words.length > 1 && ms.words.length > 1) return false; // «ANTI …» alone
    // one word in common and each its own other words («BANDE PLATRE» ≠ «BANDE GAZE»): the doses must say it
    if (shared.length == 1 &&
        s.words.length > 1 &&
        ms.words.length > 1 &&
        !_sameWords(s.words, ms.words) && // «BUC» = «BUCCAL»: one word written two ways
        (s.nums.isEmpty || s.nums.length != ms.nums.length || !s.nums.every(ms.nums.contains))) {
      return false;
    }
    if (!_formsFit(s.form, ms.form)) return false; // injection ≠ sachet, syrup ≠ tablets
    // FORTE / PLUS: one says it, the other must; ENFANT / ADULTE: two different ones differ
    // FORTE, PLUS, a slow release (LP, SR, RETARD, CHRONO), double strength (DS)
    const power = {'FORTE', 'FORT', 'PLUS', 'LP', 'SR', 'XR', 'RETARD', 'CHRONO', 'DS'};
    final pa = s.extra.intersection(power), pb = ms.extra.intersection(power);
    if (pa.length != pb.length || !pa.every(pb.contains)) return false;
    final aa = s.extra.difference(power), ab = ms.extra.difference(power);
    if (aa.isNotEmpty && ab.isNotEmpty && !aa.any(ab.contains)) return false;
    if (s.nums.isNotEmpty && ms.nums.isNotEmpty) {
      if (s.compound || ms.compound) {
        if (s.nums.length != ms.nums.length || !s.nums.every(ms.nums.contains)) return false; // 1G/125MG needs both
      } else if (!s.nums.every(ms.nums.contains) && !ms.nums.every(s.nums.contains)) {
        return false; // «125 … 120 DOSES» ≠ «250 … 120 DOSES», «5%» ≠ «2%»: each its own dose
      }
    }
    // each name has a word of its own (owner 2026-12-19: ORANGE ≠ MIEL, RAPIDE ≠ LENTE):
    // another product, unless the words are one written two ways (PAT = PATTE, BOSTER = BOOSTER)
    if (words && _ownWords(s.words, ms.words)) return false;
    if (s.vol.isNotEmpty && ms.vol.isNotEmpty && !s.vol.any(ms.vol.contains)) return false; // 20ML ≠ 50ML
    if (s.pack.isNotEmpty && ms.pack.isNotEmpty && !s.pack.any(ms.pack.contains)) return false; // B/16 ≠ B/12
    return true;
  }

  static bool _ownWords(List<String> a, List<String> b) {
    final onlyA = a.toSet().difference(b.toSet()).toList();
    final onlyB = b.toSet().difference(a.toSet()).toList();
    if (onlyA.isEmpty || onlyB.isEmpty) return false;
    final leftB = [...onlyB];
    final leftA = [
      for (final x in onlyA)
        if (!leftB.any((y) => _sameWord(x, y))) x,
    ];
    leftB.removeWhere((y) => onlyA.any((x) => _sameWord(x, y)));
    return leftA.isNotEmpty && leftB.isNotEmpty;
  }

  /// Every word of each is the other's, written its own way.
  static bool _sameWords(List<String> a, List<String> b) {
    final onlyA = a.toSet().difference(b.toSet()), onlyB = b.toSet().difference(a.toSet());
    return onlyA.every((x) => onlyB.any((y) => _sameWord(x, y))) && onlyB.every((y) => onlyA.any((x) => _sameWord(x, y)));
  }

  /// One word written two ways: an abbreviation (NRSS, NOURSS), a typo (BOSTER).
  static bool _sameWord(String x, String y) {
    if (x[0] != y[0]) return false;
    final (short, long) = x.length <= y.length ? (x, y) : (y, x);
    var i = 0;
    for (var j = 0; j < long.length && i < short.length; j++) {
      if (long.codeUnitAt(j) == short.codeUnitAt(i)) i++;
    }
    // an abbreviation keeps half the word at least (BUC = BUCCAL, not ANTI = ARTHODONTIC)
    if (i == short.length && short.length >= 2 && short.length * 2 >= long.length) return true;
    return short.length >= 4 && _distance(x, y) <= 2;
  }

  static int _distance(String a, String b) {
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = [i, ...List<int>.filled(b.length, 0)];
      for (var j = 1; j <= b.length; j++) {
        final c = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + c].reduce((p, q) => p < q ? p : q);
      }
      prev = cur;
    }
    return prev[b.length];
  }

  static bool _formsFit(String? a, String? b) {
    if (a == null || b == null || a == b) return true;
    const gelOk = {'solid', 'topical'};
    if (a == 'gel') return gelOk.contains(b);
    if (b == 'gel') return gelOk.contains(a);
    return false;
  }

  /// [m] can be the medicine of [name] (the admin's list: these first).
  bool fits(String name, T m) {
    final ms = [
      for (final e in _meds)
        if (e.$1.id == m.id) e.$2,
    ];
    return ms.isNotEmpty && _fits(_Sig.of(name), ms.first);
  }

  /// The form of [name] in Arabic, or null when the name does not say it.
  static String? formOf(String name) => _Sig.formNames[_Sig.of(name).form];

  /// Two names that cannot be one medicine (owner 2026-12-25): another box
  /// count («B/10» ≠ «B/20»), another strength («10MG» ≠ «20MG»), another form.
  static bool clash(String a, String b) {
    final (x, y) = (_Sig.of(a), _Sig.of(b));
    if (x.pack.isNotEmpty && y.pack.isNotEmpty && !x.pack.any(y.pack.contains)) return true;
    if (x.nums.isNotEmpty && y.nums.isNotEmpty) {
      if (x.compound || y.compound) {
        if (x.nums.length != y.nums.length || !x.nums.every(y.nums.contains)) return true;
      } else if (!x.nums.every(y.nums.contains) && !y.nums.every(x.nums.contains)) {
        return true;
      }
    }
    if (x.form != null && y.form != null && x.form != y.form) return true;
    // on the skin: a cream, an ointment and a lotion are three
    final (ka, kb) = (_skin(a), _skin(b));
    return ka != null && kb != null && ka != kb;
  }

  static String? _skin(String name) {
    final w = RegExp('[A-Z]+').allMatches(name.toUpperCase()).map((m) => m[0]!).toSet();
    if (w.intersection(const {'CREME', 'CREM', 'CREAM', 'CREAME'}).isNotEmpty) return 'cream';
    if (w.intersection(const {'POMMADE', 'POM', 'POMD', 'PDE', 'PMD', 'POMADE'}).isNotEmpty) return 'ointment';
    if (w.contains('LOTION')) return 'lotion';
    return null;
  }

  /// The medicine of [name]: (it, or null with the possible ones).
  (T?, List<T>) match(String name) {
    final s = _Sig.of(name);
    final cands = <String, (T, _Sig)>{};
    for (final k in s.keys) {
      for (final e in _index[k] ?? <(T, _Sig)>[]) {
        cands[e.$1.id] = e;
      }
    }
    final scored = <(int, T)>[];
    for (final (m, ms) in cands.values) {
      if (!_fits(s, ms)) continue;
      final shared = s.words.toSet().intersection(ms.words.toSet());
      var score = shared.length * 2;
      if (s.nums.isNotEmpty && ms.nums.isNotEmpty) score += 3;
      if (s.form != null && ms.form != null) score += s.form == ms.form ? 2 : 0;
      if ((s.form == null) != (ms.form == null)) score -= 2; // one says its form, the other does not
      if (s.pack.isNotEmpty && ms.pack.isNotEmpty) score += s.pack.any(ms.pack.contains) ? 4 : -3;
      if (s.nums.isNotEmpty != ms.nums.isNotEmpty) score -= 1;
      score -= (s.words.length - shared.length) + (ms.words.length - shared.length); // «… cortancyl»: a word more
      if (SupplierFile.key(name) == SupplierFile.key(m.name)) score += 20; // the very same name
      scored.add((score, m));
    }
    if (scored.isEmpty) {
      // only names with a word of their own: maybe the same, maybe not — the admin says (once: remembered)
      final loose = [
        for (final (m, ms) in cands.values)
          if (_fits(s, ms, words: false)) m,
      ];
      return (null, loose.take(4).toList());
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    // a lab on one side only: maybe another lab's — the admin says
    final best = cands[scored.first.$2.id]!.$2;
    if (s.labs.isEmpty != best.labs.isEmpty) return (null, [for (final e in scored.take(4)) e.$2]);
    if (scored.length > 1 && scored[0].$1 == scored[1].$1 && SupplierFile.key(scored[0].$2.name) != SupplierFile.key(scored[1].$2.name)) {
      return (
        null,
        [
          for (final e in scored.take(4))
            if (e.$1 == scored[0].$1) e.$2,
        ],
      );
    }
    return (scored.first.$2, const []);
  }
}
