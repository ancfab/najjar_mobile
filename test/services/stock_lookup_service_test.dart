// Unit tests for the StockLookupService contract's only production
// implementation, UnconfiguredStockLookupService: it must always return a
// controlled StockLookupMappingNotConfigured result (never throw, never
// return fake stock data) since the scan/manual code identity and the
// backend-side lookup contract are unresolved.

import 'package:flutter_test/flutter_test.dart';

import 'package:anc_fabrics/services/stock_lookup_service.dart';

void main() {
  group('UnconfiguredStockLookupService', () {
    test(
      'returns StockLookupMappingNotConfigured carrying the raw code',
      () async {
        const service = UnconfiguredStockLookupService();

        final result = await service.lookup('ITEM-0042');

        expect(result, isA<StockLookupMappingNotConfigured>());
        expect(result.rawCode, 'ITEM-0042');
      },
    );

    test('never returns success or fake stock data', () async {
      const service = UnconfiguredStockLookupService();

      final result = await service.lookup('012345678905');

      expect(result, isNot(isA<StockLookupSuccess>()));
    });

    test('is stable across repeated calls with different codes', () async {
      const service = UnconfiguredStockLookupService();

      final first = await service.lookup('CODE-A');
      final second = await service.lookup('CODE-B');

      expect(first.rawCode, 'CODE-A');
      expect(second.rawCode, 'CODE-B');
      expect(first, isA<StockLookupMappingNotConfigured>());
      expect(second, isA<StockLookupMappingNotConfigured>());
    });
  });

  group('StockLookupSuccess', () {
    test('carries only the fields explicitly provided, nulling the rest', () {
      final result = StockLookupSuccess(
        'ITEM-0042',
        scannedAt: DateTime(2026, 1, 1),
        itemNo: 'ITEM-0042',
        description: 'Egyptian Cotton Sateen',
      );

      expect(result.itemNo, 'ITEM-0042');
      expect(result.description, 'Egyptian Cotton Sateen');
      expect(result.batchReference, isNull);
      expect(result.availabilityByLocation, isEmpty);
    });

    test('carries the given per-location availability list unchanged', () {
      final result = StockLookupSuccess(
        '1038 01',
        scannedAt: DateTime(2026, 1, 1),
        itemNo: '1038 01',
        availabilityByLocation: const [
          StockLocationAvailability(
            locationCode: 'BEIRUT',
            remainingQuantity: 80,
            unitOfMeasureCode: 'MT',
          ),
          StockLocationAvailability(
            locationCode: 'TRIPOLI',
            remainingQuantity: 20,
            unitOfMeasureCode: 'MT',
          ),
        ],
      );

      expect(result.availabilityByLocation, hasLength(2));
      expect(result.availabilityByLocation.first.locationCode, 'BEIRUT');
      expect(result.availabilityByLocation.first.remainingQuantity, 80);
    });
  });

  group('StockLocationAvailability.availabilityLevel', () {
    StockAvailabilityLevel levelFor(num quantity, String unit) =>
        StockLocationAvailability(
          locationCode: 'LOC',
          remainingQuantity: quantity,
          unitOfMeasureCode: unit,
        ).availabilityLevel;

    test('meters: < 10 out, 10 <= q <= 50 low, > 50 available', () {
      expect(levelFor(-5, 'MT'), StockAvailabilityLevel.outOfStock);
      expect(levelFor(0, 'MT'), StockAvailabilityLevel.outOfStock);
      expect(levelFor(9.99, 'MT'), StockAvailabilityLevel.outOfStock);
      expect(levelFor(10, 'MT'), StockAvailabilityLevel.low);
      expect(levelFor(50, 'MT'), StockAvailabilityLevel.low);
      expect(levelFor(50.01, 'MT'), StockAvailabilityLevel.available);
      expect(levelFor(150, 'MT'), StockAvailabilityLevel.available);
    });

    test('non-meters units ignore the meters bands', () {
      expect(levelFor(5, 'YD'), StockAvailabilityLevel.available);
      expect(levelFor(1, 'PCS'), StockAvailabilityLevel.available);
      expect(levelFor(0, 'PCS'), StockAvailabilityLevel.outOfStock);
    });

    test('is per location — never affected by other locations', () {
      final success = StockLookupSuccess(
        'ITEM',
        scannedAt: DateTime(2026),
        availabilityByLocation: const [
          StockLocationAvailability(
            locationCode: 'A',
            remainingQuantity: 30,
            unitOfMeasureCode: 'MT',
          ),
          StockLocationAvailability(
            locationCode: 'B',
            remainingQuantity: 25,
            unitOfMeasureCode: 'MT',
          ),
        ],
      );
      // Summed (55 m) the item is available, but each location alone is
      // in the low-stock band.
      expect(
        success.combinedAvailabilityLevel,
        StockAvailabilityLevel.available,
      );
      expect(
        success.availabilityByLocation.map((e) => e.availabilityLevel),
        everyElement(StockAvailabilityLevel.low),
      );
    });
  });

  group('StockLocationAvailability', () {
    test('two instances with the same fields compare equal', () {
      const a = StockLocationAvailability(
        locationCode: 'BEIRUT',
        remainingQuantity: 80,
        unitOfMeasureCode: 'MT',
      );
      const b = StockLocationAvailability(
        locationCode: 'BEIRUT',
        remainingQuantity: 80,
        unitOfMeasureCode: 'MT',
      );

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('a different locationCode, quantity, or unit is not equal', () {
      const base = StockLocationAvailability(
        locationCode: 'BEIRUT',
        remainingQuantity: 80,
        unitOfMeasureCode: 'MT',
      );

      expect(
        base,
        isNot(
          const StockLocationAvailability(
            locationCode: 'TRIPOLI',
            remainingQuantity: 80,
            unitOfMeasureCode: 'MT',
          ),
        ),
      );
      expect(
        base,
        isNot(
          const StockLocationAvailability(
            locationCode: 'BEIRUT',
            remainingQuantity: 20,
            unitOfMeasureCode: 'MT',
          ),
        ),
      );
      expect(
        base,
        isNot(
          const StockLocationAvailability(
            locationCode: 'BEIRUT',
            remainingQuantity: 80,
            unitOfMeasureCode: 'PCS',
          ),
        ),
      );
    });

    group('isLowStockInMeters', () {
      test('10 m (the floor, inclusive) is low stock', () {
        const availability = StockLocationAvailability(
          locationCode: 'BEIRUT',
          remainingQuantity: 10,
          unitOfMeasureCode: 'MT',
        );

        expect(availability.isLowStockInMeters, isTrue);
        expect(availability.isUnavailableInMeters, isFalse);
      });

      test('50 m (the ceiling, inclusive) is low stock', () {
        const availability = StockLocationAvailability(
          locationCode: 'BEIRUT',
          remainingQuantity: 50,
          unitOfMeasureCode: 'MT',
        );

        expect(availability.isLowStockInMeters, isTrue);
      });

      test('50.01 m (just above the ceiling) is not low stock', () {
        const availability = StockLocationAvailability(
          locationCode: 'BEIRUT',
          remainingQuantity: 50.01,
          unitOfMeasureCode: 'MT',
        );

        expect(availability.isLowStockInMeters, isFalse);
        expect(availability.isUnavailableInMeters, isFalse);
      });

      test('9.99 m (below the floor) is unavailable, not low stock', () {
        const availability = StockLocationAvailability(
          locationCode: 'BEIRUT',
          remainingQuantity: 9.99,
          unitOfMeasureCode: 'MT',
        );

        expect(availability.isUnavailableInMeters, isTrue);
        expect(availability.isLowStockInMeters, isFalse);
      });

      test('a non-meters unit below the floor is never unavailable by this '
          'rule — it is meters-specific', () {
        const availability = StockLocationAvailability(
          locationCode: 'BEIRUT',
          remainingQuantity: 2,
          unitOfMeasureCode: 'YD',
        );

        expect(availability.isUnavailableInMeters, isFalse);
        expect(availability.isLowStockInMeters, isFalse);
      });

      test('150 m is not low stock', () {
        const availability = StockLocationAvailability(
          locationCode: 'BEIRUT',
          remainingQuantity: 150,
          unitOfMeasureCode: 'MT',
        );

        expect(availability.isLowStockInMeters, isFalse);
      });

      test('a non-meters unit inside the band is never low stock — the rule '
          'is meters-specific', () {
        const availability = StockLocationAvailability(
          locationCode: 'BEIRUT',
          remainingQuantity: 15,
          unitOfMeasureCode: 'YD',
        );

        expect(availability.isLowStockInMeters, isFalse);
      });

      test('PCS inside the band is never low stock', () {
        const availability = StockLocationAvailability(
          locationCode: 'BEIRUT',
          remainingQuantity: 5,
          unitOfMeasureCode: 'PCS',
        );

        expect(availability.isLowStockInMeters, isFalse);
      });
    });
  });
}
