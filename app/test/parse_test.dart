import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmamarche/core/supplier_file.dart';
import 'package:pharmamarche/data/models.dart';

void main() {
  test('a supplier PDF reads into priced lines', () {
    final f = File(Platform.environment['PDF'] ?? '');
    if (!f.existsSync()) return;
    final lines = SupplierFile.readPdf(f.readAsBytesSync());
    stdout.writeln('${lines.length} lines');
    for (final l in lines.take(8)) {
      stdout.writeln('${l.name} | ${l.price}');
    }
    expect(lines, isNotEmpty);
  });

  test('two suppliers\' names for one medicine match', () {
    final m = NameMatcher<Product>(const [
      Product('1', 'PARACETAMOL 500MG CP B/20'),
      Product('2', 'PARACETAMOL 120MG/5ML SIROP'),
      Product('3', 'AMOXICILLINE 500MG GELULE B/12'),
    ]);
    expect(m.match('PARACETAMOL 500 MG COMPRIME BT 20').$1?.id, '1');
    expect(m.match('Paracetamol sirop 120mg/5ml').$1?.id, '2');
    expect(m.match('IBUPROFENE 400MG').$1, isNull);
  });

  test('the form and the doses decide (owner 2026-12-18: INJ is not a sachet)', () {
    final m = NameMatcher<Product>(const [
      Product('s', 'ACLAV 1G/125MG SCHT B/12'),
      Product('s5', 'ACLAV 500 MG/62.5 MG SCHT B/12'),
      Product('sy', 'ACLAV 100MG SIROP FL/60ML ENFANT'),
      Product('mx', 'MOXACLAV FORTE SP 50ML'),
      Product('p', 'PARACETAMOL 1G CP B/8'),
      Product('a', 'ACUPAN 20MG AB B/5'),
    ]);
    // an injection is none of the sachets / syrups
    expect(m.match('ACLAV 1G INJ B/1').$1, isNull);
    expect(m.fits('ACLAV 1G INJ B/1', const Product('s', 'ACLAV 1G/125MG SCHT B/12')), isFalse);
    // the same sachet written another way: ST, 1000MG
    expect(m.match('ACLAV 1000MG/125MG ST B/12').$1?.id, 's');
    expect(m.match('ACLAV 1G/125MG SACHET BT/12').$1?.id, 's');
    // 1G = 1000MG
    expect(m.match('PARACETAMOL 1000 MG COMPRIME B/8').$1?.id, 'p');
    // AB = ampoule = injection
    expect(m.match('ACUPAN 20MG INJ B/5').$1?.id, 'a');
    expect(NameMatcher.formOf('ACLAV 1G INJ B/1'), 'حقن');
    expect(NameMatcher.formOf('ACLAV 1G/125MG ST'), 'ساشيه');
  });

  test('the owner\'s lists: what is not the same medicine (CHIVA vs ESMV, 2026-12-18)', () {
    bool same(String a, String b) => NameMatcher<Product>([Product('x', b)]).fits(a, Product('x', b));
    expect(same('ALCOOL 90 COOPER 125 ML', 'ALCOOL 70 COOPER FL/125 ML'), isFalse);
    expect(same('KETOCONAZOLE SAVON -EITOZOLE- 75GM', 'KETOCONAZOLE SACHETS B/8'), isFalse);
    expect(same('KINAL CAFEINE+PARACETAMOL * B/180', 'KINAL IBU SUSP. 100MG FL/60ML'), isFalse);
    expect(same('PARACETAMOL SP PAREMOL+SERINGUE F/100ML', 'PARACETAMOL 1G ING 100ML SWISS PARA'), isFalse);
    expect(same('PROFENID INJ -KETOPROFEN - INJ IV B/10', 'PROFENID 50MG B/24 GEL FR'), isFalse);
    expect(same('DICLOFENAC PDE GEL 50G SYNMEX', 'DICLOFENAC 50MG PL/10 DICLOLAB'), isFalse);
    expect(same('DAFALGAN 500 MG CP SEC -3673047', 'DAFALGAN 500MG EFFE B/16'), isFalse);
    expect(same('DOLIMEX MIGRAINE CP EFF B/16', 'DOLIMEX 1G CP EFF B/8'), isFalse);
    expect(same('CEZED 5MG/10MG B/30 CP À CROQUER', 'CEZED 500MG/10MG CP A CROQUER B/30'), isFalse);
    expect(same('LIDOCAINE 2% INJ 20ML -LIDONI', 'LIDOCAINE 2% INJ 50ML LINGOLAB'), isFalse);
    expect(same('BANDE PLATRE 10*3.6 SUMBOW', 'BANDE GAZE 10 CM X 5M ZHEJIANG'), isFalse);
    expect(same('NATUREX PASTILLES GINGEMBRE B/12', 'NATUREX PAST MENTHE B/12'), isFalse);
    expect(same('OLIGOBS PROCREA.M+ B/30 SACH HOMME', 'OLIGOBS ALLAITEMENT B/60'), isFalse);
    expect(same('SOCLAV 1000 MG B/16 SACHT', 'SOCLAV 1000 MG B/12 SACHT'), isFalse);
    // two labs, or a brand against the molecule (owner 2026-12-19)
    expect(same('AMLODIPINE SHEFA 5MG B/60 CP', 'AMLODIPINE 5MG B/60 CP AURA'), isFalse);
    expect(same('AMLODIPINE SHEFA 5MG B/60 CP', 'AMLION 5MG B/60 AMLODIPINE'), isFalse);
    expect(same('AMOXICILLINE 500MG GELULE B/12 BASI', 'AMOXICILLINE 500MG GEL B/12 AURA'), isFalse);
    // CRE is CREAT; a lab on one side only is asked, never taken (owner 2026-12-20)
    expect(same('COTRIM CRE 480 CP BL10X10', 'COTRIM 480MG CP PLQ/10 CREAT'), isTrue);
    bool taken(String a, String b) => NameMatcher<Product>([Product('x', b)]).match(a).$1 != null;
    expect(taken('METHYLDOPA 250 MG CP CREAT PL/10', 'METHYLDOPA 250MG PL'), isFalse);
    expect(taken('AMPICILLINE 1G INJ PHILCO', 'AMPICILLINE 1G AI B/1 INJECTABLE'), isFalse);
    expect(taken('CAMLODIN 5MG CP B/30', 'CAMLODIN 5MG B/30 CP SQR'), isFalse);
    expect(taken('VIGOREX 50MG CP B/4 CP-SQUARE', 'VIGOREX 50MG CP B/4 SQR'), isTrue);
    expect(taken('COTRIM CRE 480 CP BL10X10', 'COTRIM 480MG CP PLQ/10 CREAT'), isTrue);
    // digits before the name: a substitute (owner 2026-12-19)
    expect(same('333333BETADINE ROUGE LABODINE 125ML SOL SC', 'BETADINE ROUGE 125ML'), isFalse);
    expect(same('333333BETADINE ROUGE LABODINE 125ML SOL SC', 'BETADINE ROUGE LABODINE 125ML SOL SCRUB 4'), isTrue);
    expect(same('333333BETADINE ROUGE LABODINE 125ML SOL SC', 'LABODINE ROUGE 125ML'), isTrue);
    // CP EFF is effervescent; a vapour rub is no syrup (owner 2026-12-19)
    expect(same('ISOLONE 5MG CP B/30', 'ISOLONE 5MG CP EFF B/30'), isFalse);
    expect(same('LITACOLD BEBE VAPOUR RUB POT/44G', 'LITACOLD SIROP'), isFalse);
    expect(same('LITACOLD SP', 'LITACOLD SIROP'), isTrue);
    // and what is
    expect(same('AMLODIPINE 5MG CP B/60 AURA', 'AMLODIPINE AURA 5MG B/60 COMP'), isTrue);
    expect(same('HALDOL 5MG B/30 CP', 'HALDOL 5MG COMP'), isTrue);
    expect(same('MEDICLAV 1000/125MG SACHT B/12', 'MEDICLAV 1000MG/125 B/12 ST'), isTrue);
    expect(same('GACET 100 MG (DOLIPRANE) ST B/10 SQUAR', 'GACET 100MG (DOLIPRANE) ST B/10 SQUAR'), isTrue);
    expect(same('PREGA 25MG GÉLULE B/56', 'PREGA 25MG GEL B/56'), isTrue);
    expect(same('ZAMOX 1000MG SCHT B/12', 'ZAMOX 1000 SCHT 1G B/12'), isTrue);
    expect(same('IMODIUM 2MG COMP B/20', 'IMODIUM 2MG COMP'), isTrue);
    expect(same('CALGIN INJ B/10-NOVALGIN', 'CALGIN 500MG/ML IM / IV INJ B/10 AMP* NOVALGIN'), isTrue);
    expect(same('RHINATHIOL 5% SIROP 125ML AD FR', 'RHINATHIOL SIROP 125ML AD FR 5%'), isTrue);
  });

  test('the very same name wins (owner 2026-12-19)', () {
    final m = NameMatcher<Product>(const [
      Product('a', 'ISOLONE 5MG CP B/30'),
      Product('b', 'ISOLONE 5MG CP B/30 cortancyl'),
      Product('c', 'ISOLONE 5MG CP EFF B/30'),
      Product('d', 'LITACOLD SIROP'),
      Product('e', 'LITACOLD CP B/20X4'),
    ]);
    expect(m.match('ISOLONE 5MG CP B/30').$1?.id, 'a');
    expect(m.match('LITACOLD SP').$1?.id, 'd');
  });

  test('the doses in parentheses decide, and one name twice is one (owner 2026-12-19)', () {
    final m = NameMatcher<Product>(const [
      Product('g1000', 'GLUKEX -M (JANUMET 50MG / 1000MG) B/60 C'),
      Product('v1', 'VIT B DENK PLQ/10'),
      Product('v2', 'VIT B DENK PLQ/10'),
    ]);
    // 50/500 is another medicine than 50/1000: never the same
    expect(m.match('GLUKEX -M (JANUMET 50MG / 500MG) B/60 CP').$1, isNull);
    expect(m.fits('GLUKEX -M (JANUMET 50MG / 500MG) B/60 CP', const Product('g1000', 'GLUKEX -M (JANUMET 50MG / 1000MG) B/60 C')), isFalse);
    expect(m.match('GLUKEX-M (JANUMET 50MG/1000MG) B/60 CP').$1?.id, 'g1000');
    // the same name twice in the catalogue: no question
    expect(m.match('VIT B DENK PLQ/10').$1, isNotNull);
  });

  test('each its own dose, each its own word (owner 2026-12-19)', () {
    const ticamet = Product('t250', 'TICAMET (SERETIDE) 250 AEROSOL 120 DOSES');
    const miel = Product('miel', 'NATUREX PAST MIEL B/12');
    const lente = Product('lente', 'HUMODAR INSULINE LENTE C25 100R INJ 100UI/M');
    final m = NameMatcher<Product>(const [
      ticamet,
      miel,
      lente,
      Product('mx2', 'MINOXIDIL 2% 60ML B3 ANTI CHUT DGX'),
      Product('al70', 'ALCOOL 70 COOPER FL/125 ML'),
      Product('lib', 'LIBERTY -72 1MG5 CP B/1'),
      Product('shield', 'SHIELD PATTE HERBAL'),
      Product('vitis', 'VITIS BB SENSITIVE 500ML'),
      Product('boost', 'FINE SUPER HAIR BOSTER'),
    ]);
    expect(m.match('TICAMET (SERETIDE) 125 AEROSOL 120 DOSES').$1, isNull);
    expect(m.fits('TICAMET (SERETIDE) 125 AEROSOL 120 DOSES', ticamet), isFalse);
    expect(m.match('MINOXIDIL 5% B3 FL/60ML SOLUTION').$1, isNull);
    expect(m.match('ALCOOL 90 COOPER 125 ML').$1, isNull);
    // another word each: never matched by itself, asked (and remembered)
    expect(m.fits('NATUREX PAST ORANGE B/12', miel), isFalse);
    expect(m.match('NATUREX PAST ORANGE B/12').$2.map((p) => p.id), contains('miel'));
    expect(m.fits('HUMODAR INSULINE RAPIDE R 100R INJ 100UI', lente), isFalse);
    // one word written two ways: the same
    expect(m.match('LIBERTY-72 1.5MG CP B/1').$1?.id, 'lib');
    expect(m.match('SHIELD PAT HERBAL').$1?.id, 'shield');
    expect(m.match('VITIS SENSITIVE BAIN DE BOUCHE 500ML').$1?.id, 'vitis');
    expect(m.match('FINE SUPER HAIR BOOSTER').$1?.id, 'boost');
  });
}
