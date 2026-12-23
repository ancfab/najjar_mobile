/// Purpose: The single frontend contract Scan Stock's camera/barcode scan
/// path and manual-entry fallback both call to resolve a raw scanned/typed
/// code into stock information — see [StockLookupService.lookup].
///
/// CONFIRMED(stock-lookup contract): the identity carried by a decoded/typed
/// code is an exact Business Central `itemNo` — never `commonItemNo`,
/// `gtin`, a batch/lot reference, or a sales/purchase-order `No`. The
/// production implementation, `ApiStockLookupService`, resolves it via
/// `GET /api/business-central/inventory?item_no=...`. This file stays the
/// shared frontend contract so [ScanStockScreen] never depends on
/// `ApiStockLookupService`/`InventoryService` directly.
/// [UnconfiguredStockLookupService] remains for tests/backward compatibility
/// only — it is no longer the production default.
library;

/// Sealed outcome of one [StockLookupService.lookup] call. The UI switches
/// on the concrete subtype rather than inspecting a status code/string, so
/// every call site is forced to handle every outcome explicitly.
sealed class StockLookupResult {
  const StockLookupResult(this.rawCode);

  /// The trimmed raw code the lookup was performed for (as scanned or
  /// typed) — always present, even on failure, so the UI can show the user
  /// what was searched for.
  final String rawCode;
}

/// One location/unit-of-measure's aggregated open remaining quantity for a
/// single [StockLookupSuccess] — see [StockLookupSuccess.availabilityByLocation].
///
/// Represents the sum of every open inventory row sharing the same
/// [locationCode]/[unitOfMeasureCode] pair for the looked-up item. Different
/// locations, and different units of measure at the same location, are
/// always kept as separate entries — never combined into one total.
final class StockLocationAvailability {
  const StockLocationAvailability({
    required this.locationCode,
    required this.remainingQuantity,
    required this.unitOfMeasureCode,
  });

  final String locationCode;
  final num remainingQuantity;
  final String unitOfMeasureCode;

  /// The only Business Central [unitOfMeasureCode] value confirmed (across
  /// every fixture/tested payload) to represent meters — see this class's
  /// doc comment. No other observed code (e.g. `YD`, `PCS`) is meters, so
  /// [isLowStockInMeters] must never fire for them.
  static const String _metersUnitOfMeasureCode = 'MT';

  /// The low-stock ceiling, in meters: at or below this quantity (and at or
  /// above [unavailableBelowMeters]) the item reads as "contact the orders
  /// department" and the exact figure is never shown.
  ///
  /// Business rule (meters only): `< 10` is unavailable, `10..50` is low
  /// stock, `> 50` is available. Below the low-stock ceiling the quantity is
  /// hidden entirely.
  static const num lowStockThresholdMeters = 50;

  /// The unavailable floor, in meters: below this quantity there is too
  /// little left to sell, so the item reads as unavailable rather than as
  /// low stock.
  static const num unavailableBelowMeters = 10;

  /// True when [unitOfMeasureCode] is meters — the single source of truth
  /// every screen displaying per-location availability must check to tell
  /// apart "MT, available" from "not MT" before choosing a visual
  /// available/warning treatment (green/yellow background, etc.): unlike
  /// [isLowStockInMeters], this is `true` for an above-threshold MT entry
  /// too, so `!isLowStockInMeters` must never be read as "should render as
  /// the MT-available state" — a non-MT entry also makes that `true` while
  /// meaning something else entirely (no MT threshold rule applies at all).
  bool get isMeasuredInMeters => unitOfMeasureCode == _metersUnitOfMeasureCode;

  /// True when this entry is measured in meters and [remainingQuantity]
  /// falls in the low-stock band — at or above [unavailableBelowMeters] and
  /// at or below [lowStockThresholdMeters]. The single source of truth every
  /// screen displaying per-location availability (`ScanStockScreen`, the
  /// Home screen's Check Availability card) must branch on instead of
  /// duplicating the comparison. Always `false` for a non-meters
  /// [unitOfMeasureCode] — this rule is meters-specific and must not affect
  /// other units of measure (e.g. yards, pieces).
  bool get isLowStockInMeters =>
      isMeasuredInMeters &&
      remainingQuantity >= unavailableBelowMeters &&
      remainingQuantity <= lowStockThresholdMeters;

  /// True when this entry is measured in meters and [remainingQuantity] is
  /// below [unavailableBelowMeters] — too little left to sell, so it reads
  /// as unavailable rather than as low stock. Always `false` for a
  /// non-meters [unitOfMeasureCode], for the same reason as
  /// [isLowStockInMeters].
  bool get isUnavailableInMeters =>
      isMeasuredInMeters && remainingQuantity < unavailableBelowMeters;

  /// This single location's status, using exactly the same rules as
  /// [StockLookupSuccess.combinedAvailabilityLevel] but applied to this
  /// entry alone (never summed with other locations):
  /// - nothing remaining (`<= 0`), or meters below
  ///   [unavailableBelowMeters] → [StockAvailabilityLevel.outOfStock];
  /// - meters in the low-stock band ([isLowStockInMeters]) →
  ///   [StockAvailabilityLevel.low];
  /// - otherwise → [StockAvailabilityLevel.available].
  ///
  /// Used by the Stock tab to decide, per location (never summed across
  /// locations), whether its real quantity may be shown: only an
  /// [StockAvailabilityLevel.available] location shows its figure; low and
  /// unavailable locations show their status label only.
  StockAvailabilityLevel get availabilityLevel {
    if (remainingQuantity <= 0 || isUnavailableInMeters) {
      return StockAvailabilityLevel.outOfStock;
    }
    if (isLowStockInMeters) return StockAvailabilityLevel.low;
    return StockAvailabilityLevel.available;
  }

  @override
  bool operator ==(Object other) =>
      other is StockLocationAvailability &&
      other.locationCode == locationCode &&
      other.remainingQuantity == remainingQuantity &&
      other.unitOfMeasureCode == unitOfMeasureCode;

  @override
  int get hashCode =>
      Object.hash(locationCode, remainingQuantity, unitOfMeasureCode);

  @override
  String toString() =>
      'StockLocationAvailability(locationCode: $locationCode, '
      'remainingQuantity: $remainingQuantity, '
      'unitOfMeasureCode: $unitOfMeasureCode)';
}

/// A stock record was found for [rawCode].
///
/// Every field besides [rawCode]/[scannedAt]/[availabilityByLocation] is
/// nullable and must only be populated with a value actually returned by the
/// lookup implementation — never a placeholder/fake value invented to make
/// the result card look more complete. [batchReference] in particular has no
/// documented source field on the confirmed inventory contract (see
/// `ApiStockLookupService`) and must stay `null` in production.
class StockLookupSuccess extends StockLookupResult {
  const StockLookupSuccess(
    super.rawCode, {
    required this.scannedAt,
    this.itemNo,
    this.description,
    this.batchReference,
    this.availabilityByLocation = const [],
    this.expectedRestockDate,
  });

  /// When this lookup completed, for display and for [scannedAt] on the
  /// persisted last-scan record.
  final DateTime scannedAt;

  final String? itemNo;
  final String? description;
  final String? batchReference;

  /// Open remaining quantity, aggregated by (location, unit of measure) —
  /// see [StockLocationAvailability]. Empty when the lookup implementation
  /// has no per-location breakdown to report (e.g. a fake used by a test
  /// that doesn't exercise availability display).
  final List<StockLocationAvailability> availabilityByLocation;

  /// The earliest purchase-order `Expected_Receipt_Date` strictly after the
  /// lookup date for this exact item, or `null` when no incoming stock is
  /// on order (or the purchase-orders fetch failed — it's best-effort and
  /// must never fail the main lookup). Populated by `ApiStockLookupService`
  /// only when the item is out of stock (see
  /// [combinedAvailabilityLevel]), and shown beside the out-of-stock status
  /// on the Home Check Availability card and the Scan Stock result card as
  /// "stock expected by this date".
  final DateTime? expectedRestockDate;

  /// A single, location-agnostic availability classification for this item,
  /// summing every location's open remaining quantity — the Home Check
  /// Availability card shows one status per variation, never a per-location
  /// breakdown.
  ///
  /// The MT threshold rule (see
  /// [StockLocationAvailability.lowStockThresholdMeters] and
  /// [StockLocationAvailability.unavailableBelowMeters]) is applied to the
  /// *summed* meters quantity here:
  /// - Any meters (`MT`) entries → classify on their summed remaining
  ///   quantity: `> 50` [StockAvailabilityLevel.available], `10..50`
  ///   [StockAvailabilityLevel.low], `< 10`
  ///   [StockAvailabilityLevel.outOfStock].
  /// - No meters entries, but other units summing above zero →
  ///   [StockAvailabilityLevel.available].
  /// - Nothing left anywhere (no entries, or every summed quantity `<= 0`) →
  ///   [StockAvailabilityLevel.outOfStock].
  ///
  /// Never exposes the underlying quantity — callers render a status label
  /// and colour only.
  StockAvailabilityLevel get combinedAvailabilityLevel {
    final meters = availabilityByLocation
        .where((entry) => entry.isMeasuredInMeters)
        .toList(growable: false);
    if (meters.isNotEmpty) {
      final metersTotal = meters.fold<num>(
        0,
        (sum, entry) => sum + entry.remainingQuantity,
      );
      if (metersTotal < StockLocationAvailability.unavailableBelowMeters) {
        return StockAvailabilityLevel.outOfStock;
      }
      if (metersTotal <= StockLocationAvailability.lowStockThresholdMeters) {
        return StockAvailabilityLevel.low;
      }
      return StockAvailabilityLevel.available;
    }

    final otherTotal = availabilityByLocation.fold<num>(
      0,
      (sum, entry) => sum + entry.remainingQuantity,
    );
    if (availabilityByLocation.isEmpty || otherTotal <= 0) {
      return StockAvailabilityLevel.outOfStock;
    }
    return StockAvailabilityLevel.available;
  }
}

/// The single, location-agnostic availability status shown per variation on
/// the Home Check Availability card — see
/// [StockLookupSuccess.combinedAvailabilityLevel]. Deliberately does not
/// carry the underlying quantity: the UI renders only a label and colour.
enum StockAvailabilityLevel {
  /// Summed remaining quantity is above the low-stock ceiling (or the item
  /// is stocked in a non-meters unit with a positive total).
  available,

  /// Summed meters quantity is within the low-stock band (at or above the
  /// unavailable floor, at or below the low-stock ceiling) — the UI shows
  /// "contact the orders department" copy, never the figure.
  low,

  /// Summed meters quantity is below the unavailable floor — too little left
  /// to sell — or nothing remaining across any location at all.
  outOfStock,
}

/// The lookup completed but found no stock record for [rawCode] — the
/// out-of-stock case for an item with no open inventory rows at all.
class StockLookupNotFound extends StockLookupResult {
  const StockLookupNotFound(super.rawCode, {this.expectedRestockDate});

  /// Same meaning and source as [StockLookupSuccess.expectedRestockDate]:
  /// even an item with no inventory rows can have incoming stock already on
  /// a purchase order, and the UI shows that date beside the out-of-stock
  /// status.
  final DateTime? expectedRestockDate;
}

/// [rawCode] itself failed validation before any lookup was attempted (e.g.
/// empty after trimming) — distinct from a failed/absent API result.
class StockLookupInvalidCode extends StockLookupResult {
  const StockLookupInvalidCode(super.rawCode);
}

/// A transient failure (network/protocol/unexpected HTTP status) that is
/// reasonable to retry.
class StockLookupRetryableFailure extends StockLookupResult {
  const StockLookupRetryableFailure(super.rawCode);
}

/// The backing service is reachable but reports itself temporarily
/// unavailable (e.g. the confirmed HTTP 503 case already mapped by
/// `mapBusinessCentralError`).
class StockLookupTemporarilyUnavailable extends StockLookupResult {
  const StockLookupTemporarilyUnavailable(super.rawCode);
}

/// The authenticated session is no longer valid. Mirrors
/// `SessionExpiredException`: a real adapter is expected to hand off to the
/// session coordinator itself (navigating to Login) before returning this,
/// so the UI treats it as "nothing to show here" rather than an error panel.
class StockLookupSessionExpired extends StockLookupResult {
  const StockLookupSessionExpired(super.rawCode);
}

/// The scan/manual code identity cannot be resolved to a lookup yet because
/// no production matching adapter is configured — returned by
/// [UnconfiguredStockLookupService]. Distinct from
/// [StockLookupRetryableFailure]: retrying will not help until a real
/// adapter is wired in.
class StockLookupMappingNotConfigured extends StockLookupResult {
  const StockLookupMappingNotConfigured(super.rawCode);
}

/// A failure that does not fit any other category above.
class StockLookupUnexpectedFailure extends StockLookupResult {
  const StockLookupUnexpectedFailure(super.rawCode);
}

/// Injectable seam [ScanStockScreen] depends on for every stock lookup —
/// camera/barcode detection and manual entry alike — instead of talking to
/// `ItemsService`/`InventoryService` directly. See the library doc comment
/// for why no implementation here can yet perform a real match.
abstract class StockLookupService {
  /// Resolves [rawCode] (already trimmed and confirmed non-empty by the
  /// caller) to a [StockLookupResult]. Never throws for an expected failure
  /// mode — every expected outcome is a [StockLookupResult] subtype;
  /// implementations should only let a truly unexpected exception escape,
  /// which callers treat the same as [StockLookupUnexpectedFailure].
  Future<StockLookupResult> lookup(String rawCode);
}

/// The only [StockLookupService] implementation until the scan/manual code
/// identity and a server-side lookup contract are confirmed (see the
/// library doc comment). Returns a controlled, localized "mapping not
/// configured" result instead of crashing, guessing a matching rule, or
/// paging through every `/items`/`/inventory` row to fake a client-side
/// search.
///
/// A future real adapter can reuse `ItemsService`/`InventoryService` behind
/// this same [StockLookupService] interface without any change to
/// [ScanStockScreen] or its tests (which depend only on the interface via
/// an injected fake).
class UnconfiguredStockLookupService implements StockLookupService {
  const UnconfiguredStockLookupService();

  @override
  Future<StockLookupResult> lookup(String rawCode) async {
    return StockLookupMappingNotConfigured(rawCode);
  }
}
