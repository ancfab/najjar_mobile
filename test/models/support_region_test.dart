// Unit tests for the verified per-region Contact Us / Support data in
// kSupportRegions (from ANC's own contact list, December 2026), and the SupportRegionalContact model it's built from.
// These are pure data checks: no widget pumping needed, so a future edit
// that accidentally invents or drops a verified contact field fails fast
// here.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anc_fabrics/data/support_regions_data.dart';
import 'package:anc_fabrics/models/support_region.dart';

void main() {
  SupportRegionData region(SupportRegionId id) =>
      kSupportRegions.firstWhere((r) => r.id == id);

  group('SupportRegionalContact', () {
    test('stores the required fields and defaults phone/availability to '
        'null', () {
      const contact = SupportRegionalContact(
        name: 'روى',
        category: SupportContactCategory.upholsteryFabrics,
        area: 'درعا - السويداء',
      );

      expect(contact.name, 'روى');
      expect(contact.category, SupportContactCategory.upholsteryFabrics);
      expect(contact.area, 'درعا - السويداء');
      expect(contact.phone, isNull);
      expect(contact.availability, isNull);
    });
  });

  group('SupportOfficeLocation', () {
    test('stores the required fields and defaults name/phone to null', () {
      const location = SupportOfficeLocation(
        city: 'Beirut',
        address: 'جنب السفارة الكويتية',
      );

      expect(location.city, 'Beirut');
      expect(location.address, 'جنب السفارة الكويتية');
      expect(location.name, isNull);
      expect(location.phone, isNull);
    });
  });

  group('Lebanon', () {
    test('has verified email, office, three verified phone numbers and its '
        'three area customer service contacts', () {
      final lebanon = region(SupportRegionId.lebanon);

      expect(lebanon.supportEmail, 'info@najjar-lb.com');
      expect(lebanon.officeAddress, 'طريق المطار - شركة النجار');
      expect(lebanon.hotlineNumbers, [
        '+961 79 303 551',
        '+961 81 107 942',
        '+961 76 408 455',
      ]);
      expect(lebanon.regionalContacts, hasLength(3));
      expect(
        lebanon.regionalContacts.every(
          (c) => c.category == SupportContactCategory.customerService,
        ),
        isTrue,
      );
      expect(lebanon.deliveryNote, isNull);
    });

    test('has exactly one verified office location: Beirut, with the '
        'newly supplied address (not the older Airport Road address used '
        'by the single-address officeAddress field)', () {
      final lebanon = region(SupportRegionId.lebanon);

      expect(lebanon.officeLocations, hasLength(1));
      final beirut = lebanon.officeLocations.single;
      expect(beirut.city, 'Beirut');
      expect(beirut.address, 'جنب السفارة الكويتية');
      expect(beirut.name, isNull);
      expect(beirut.phone, isNull);
    });

    test('WhatsApp goes to the general number', () {
      final lebanon = region(SupportRegionId.lebanon);

      expect(lebanon.whatsappNumber, '+961 79 303 551');
    });

    test('has no verified support-hours schedule', () {
      final lebanon = region(SupportRegionId.lebanon);

      expect(lebanon.supportHours, isNull);
    });
  });

  group('UAE', () {
    test('has the general number first, its customer service and sales '
        'representatives, and where it delivers', () {
      final uae = region(SupportRegionId.uae);

      expect(uae.supportEmail, 'accounting01@anc-uae.com');
      expect(uae.whatsappNumber, '+971 56 412 7448');
      expect(uae.hotlineNumbers, ['+971 56 412 7448', '+971 56 511 0448']);
      expect(uae.officeAddress, isNull);
      expect(
        uae.regionalContacts.where(
          (c) => c.category == SupportContactCategory.customerService,
        ),
        hasLength(2),
      );
      expect(
        uae.regionalContacts.where(
          (c) => c.category == SupportContactCategory.salesRepresentatives,
        ),
        hasLength(10),
      );
      expect(uae.deliveryNoteKey, 'supportDelivery.uae');
    });

    test('has exactly one verified office location: Sharjah, with the '
        'ANC Najjar Fabric business name', () {
      final uae = region(SupportRegionId.uae);

      expect(uae.officeLocations, hasLength(1));
      final sharjah = uae.officeLocations.single;
      expect(sharjah.city, 'Sharjah');
      expect(sharjah.address, 'المدينة الصناعية، منطقة 18');
      expect(sharjah.name, 'ANC Najjar Fabric');
      expect(sharjah.phone, isNull);
    });
  });

  group('Oman', () {
    test('has the general number, 2 customer service and 7 sales '
        'representatives, and delivers everywhere', () {
      final oman = region(SupportRegionId.oman);

      expect(oman.supportEmail, 'mhd.oman@anc-uae.com');
      expect(oman.whatsappNumber, '+968 9819 8501');
      expect(oman.hotlineNumbers, ['+968 9819 8501']);
      expect(oman.officeAddress, isNull);
      expect(
        oman.regionalContacts.where(
          (c) => c.category == SupportContactCategory.customerService,
        ),
        hasLength(2),
      );
      expect(
        oman.regionalContacts.where(
          (c) => c.category == SupportContactCategory.salesRepresentatives,
        ),
        hasLength(7),
      );
      expect(oman.deliveryNoteKey, 'supportDelivery.oman');
    });

    test('has exactly one verified office location: Muscat / Seeb', () {
      final oman = region(SupportRegionId.oman);

      expect(oman.officeLocations, hasLength(1));
      final muscat = oman.officeLocations.single;
      expect(muscat.city, 'Muscat / Seeb');
      expect(muscat.address, 'مسقط - السيب، شركة النجار للأعمال العالمية');
      expect(muscat.name, isNull);
      expect(muscat.phone, isNull);
    });
  });

  group('Iraq', () {
    test('has the general number, 7 customer service and 6 sales '
        'representatives', () {
      final iraq = region(SupportRegionId.iraq);

      expect(iraq.supportEmail, 'accounting@najjar-lb.com');
      expect(iraq.officeAddress, isNull);
      expect(iraq.whatsappNumber, '+964 751 401 8555');
      expect(iraq.hotlineNumbers, ['+964 751 401 8555']);
      expect(
        iraq.regionalContacts.where(
          (c) => c.category == SupportContactCategory.customerService,
        ),
        hasLength(7),
      );
      expect(
        iraq.regionalContacts.where(
          (c) => c.category == SupportContactCategory.salesRepresentatives,
        ),
        hasLength(6),
      );
      expect(iraq.deliveryNoteKey, 'supportDelivery.iraq');
    });

    test('has exactly two verified office locations, each with its own '
        'verified phone number: Erbil and Sulaymaniyah', () {
      final iraq = region(SupportRegionId.iraq);

      expect(iraq.officeLocations, hasLength(2));
      final erbil = iraq.officeLocations.firstWhere((l) => l.city == 'Erbil');
      final sulaymaniyah = iraq.officeLocations.firstWhere(
        (l) => l.city == 'Sulaymaniyah',
      );

      expect(erbil.address, 'شارع 60، جانب جليل خياط');
      expect(erbil.phone, '+964 751 401 8777');
      expect(erbil.name, isNull);

      expect(sulaymaniyah.address, 'شارع 60، جانب مستشفى بخشين');
      expect(sulaymaniyah.phone, '+964 751 166 1000');
      expect(sulaymaniyah.name, isNull);
    });
  });

  group('Syria', () {
    late SupportRegionData syria;

    setUp(() {
      syria = region(SupportRegionId.syria);
    });

    test('has a verified email and no direct office/hotline of its own', () {
      expect(syria.supportEmail, 'info@anc-syr.com');
      expect(syria.officeAddress, isNull);
      expect(syria.hotlineNumbers, isEmpty);
    });

    test('has exactly two verified office locations: Damascus and Aleppo, '
        'neither with a verified phone or business name', () {
      expect(syria.officeLocations, hasLength(2));
      final damascus = syria.officeLocations.firstWhere(
        (l) => l.city == 'Damascus',
      );
      final aleppo = syria.officeLocations.firstWhere(
        (l) => l.city == 'Aleppo',
      );

      expect(damascus.address, 'طريق المطار دمشق الدولي، شركة النجار');
      expect(damascus.phone, isNull);
      expect(damascus.name, isNull);

      expect(aleppo.address, 'استراد دمشق');
      expect(aleppo.phone, isNull);
      expect(aleppo.name, isNull);
    });

    test('has 7 upholstery and 2 curtains customer service, showroom '
        'sales, 8 sales representatives and careers', () {
      int count(SupportContactCategory category) =>
          syria.regionalContacts.where((c) => c.category == category).length;

      expect(count(SupportContactCategory.upholsteryFabrics), 7);
      expect(count(SupportContactCategory.curtains), 2);
      expect(count(SupportContactCategory.showroomSales), 1);
      expect(count(SupportContactCategory.salesRepresentatives), 8);
      expect(count(SupportContactCategory.careersMarketing), 1);
      expect(syria.deliveryNoteKey, 'supportDelivery.syria');
    });

    test('غيداء (Idlib) has the verified phone number', () {
      final match = syria.regionalContacts.firstWhere(
        (c) => c.name == 'غيداء' && c.area == 'إدلب',
      );
      expect(match.phone, '0989443377');
      expect(match.category, SupportContactCategory.upholsteryFabrics);
    });

    test('has no general number, so orders go to the area customer '
        'service, curtains and showroom contacts with a number', () {
      expect(syria.orderWhatsAppNumber, isNull);
      expect(syria.orderCallNumber, isNull);
      // 7 upholstery minus عز (no number of their own), 2 curtains and
      // showroom sales; never a representative or careers.
      expect(syria.orderContacts, hasLength(9));
      expect(
        syria.orderContacts.map((c) => c.category),
        isNot(contains(SupportContactCategory.salesRepresentatives)),
      );
    });

    test('عز has no phone of its own but has a verified availability '
        'window (uses the numbers already listed above)', () {
      final ezz = syria.regionalContacts.firstWhere((c) => c.name == 'عز');

      expect(ezz.phone, isNull);
      expect(ezz.availability, 'من الساعة 6 مساءً وحتى الساعة 9 مساءً');
      expect(ezz.area, 'جميع المحافظات');
    });

    test('حلا appears twice under Curtains with distinct areas/numbers', () {
      final hala = syria.regionalContacts
          .where((c) => c.name == 'حلا')
          .toList();

      expect(hala, hasLength(2));
      expect(
        hala.every((c) => c.category == SupportContactCategory.curtains),
        isTrue,
      );
      expect(hala.map((c) => c.area), containsAll(['دمشق', 'جميع المحافظات']));
      expect(
        hala.map((c) => c.phone),
        containsAll(['0989443381', '0989443382']),
      );
    });
  });

  test('every branch with a general number takes orders on it', () {
    for (final id in [
      SupportRegionId.uae,
      SupportRegionId.iraq,
      SupportRegionId.oman,
      SupportRegionId.lebanon,
    ]) {
      final branch = region(id);
      expect(branch.orderWhatsAppNumber, branch.whatsappNumber);
      expect(branch.orderCallNumber, branch.hotlineNumbers.first);
    }
  });

  test('no region has an invented support-hours schedule', () {
    for (final region in kSupportRegions) {
      expect(
        region.supportHours,
        isNull,
        reason:
            '${region.displayName} has no verified support-hours '
            'schedule',
      );
    }
  });

  group('Translation keys', () {
    test('SupportRegionId.translationKey matches supportRegion.<name> for '
        'every region', () {
      for (final id in SupportRegionId.values) {
        expect(id.translationKey, 'supportRegion.${id.name}');
      }
    });

    test('SupportCityId.translationKey matches supportCity.<name> for '
        'every city', () {
      for (final id in SupportCityId.values) {
        expect(id.translationKey, 'supportCity.${id.name}');
      }
    });

    test('SupportAreaId.translationKey matches supportArea.<name> for '
        'every area', () {
      for (final id in SupportAreaId.values) {
        expect(id.translationKey, 'supportArea.${id.name}');
      }
    });
  });

  group('Localization keys/ids on verified data', () {
    test('every office location has a cityId (city names are all '
        'confirmed for translation)', () {
      for (final region in kSupportRegions) {
        for (final location in region.officeLocations) {
          expect(
            location.cityIds,
            isNotEmpty,
            reason:
                '${region.displayName}/${location.city} has no '
                'cityIds',
          );
        }
      }
    });

    test('only the confirmed office addresses carry an addressKey; the '
        'still-unconfirmed ones do not', () {
      final uae = region(SupportRegionId.uae);
      expect(
        uae.officeLocations.single.addressKey,
        'supportAddress.uaeSharjah',
      );

      final syria = region(SupportRegionId.syria);
      final damascus = syria.officeLocations.firstWhere(
        (l) => l.city == 'Damascus',
      );
      final aleppo = syria.officeLocations.firstWhere(
        (l) => l.city == 'Aleppo',
      );
      expect(damascus.addressKey, 'supportAddress.syriaDamascus');
      expect(aleppo.addressKey, isNull);

      final iraq = region(SupportRegionId.iraq);
      for (final location in iraq.officeLocations) {
        expect(location.addressKey, isNull);
      }

      final oman = region(SupportRegionId.oman);
      expect(oman.officeLocations.single.addressKey, isNull);

      final lebanon = region(SupportRegionId.lebanon);
      expect(lebanon.officeAddressKey, 'supportAddress.lebanonOffice');
      expect(
        lebanon.officeLocations.single.addressKey,
        'supportAddress.lebanonBeirut',
      );
    });

    test('every regional contact with an area has an areaId', () {
      for (final branch in kSupportRegions) {
        for (final contact in branch.regionalContacts) {
          if (contact.area.isEmpty) continue;
          expect(
            contact.areaId,
            isNotNull,
            reason: '${contact.name} (${contact.area}) has no areaId',
          );
        }
      }
    });

    test('every area, group and delivery note is translated in English, '
        'Arabic and French', () {
      for (final file in ['english', 'arabic', 'french']) {
        final json =
            jsonDecode(File('assets/translation/$file.json').readAsStringSync())
                as Map<String, dynamic>;
        String? lookUp(String key) {
          final (section, name) = (
            key.substring(0, key.indexOf('.')),
            key.substring(key.indexOf('.') + 1),
          );
          return (json[section] as Map<String, dynamic>?)?[name] as String?;
        }

        for (final id in SupportAreaId.values) {
          expect(lookUp(id.translationKey), isNotNull, reason: '$file $id');
        }
        for (final category in SupportContactCategory.values) {
          expect(
            lookUp(category.labelKey),
            isNotNull,
            reason: '$file $category',
          );
        }
        for (final branch in kSupportRegions) {
          final key = branch.deliveryNoteKey;
          if (key != null) {
            expect(lookUp(key), isNotNull, reason: '$file $key');
          }
        }
      }
    });

    test('only عز carries an availabilityKey, matching its raw availability '
        'text', () {
      final syria = region(SupportRegionId.syria);
      final ezz = syria.regionalContacts.firstWhere((c) => c.name == 'عز');
      expect(ezz.availabilityKey, 'supportAvailability.sixPmToNinePm');

      for (final contact in syria.regionalContacts) {
        if (contact.name == 'عز') continue;
        expect(contact.availabilityKey, isNull);
      }
    });
  });
}
