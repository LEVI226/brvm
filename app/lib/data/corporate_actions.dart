import 'models.dart';

// Fractionnements vérifiés repris de brvm_bot/src/services/corporateActionService.js.
final _verifiedSplits = [
  (
    symbol: 'SNTS',
    effectiveDate: DateTime(2026, 10, 26),
    newSharesPerOldShare: 10,
    source: 'https://www.brvm.org/fr/sonatel-sn-fractionnement-de-laction',
  ),
];

/// Ramène le montant publié par la BRVM à la base du cours utilisé.
double? officialDividendOnPriceBasis(Dividend dividend, DateTime? priceDate) {
  final published = dividend.netAmount;
  if (published == null || priceDate == null) return null;
  var amount = published;
  for (final split in _verifiedSplits.where((s) => s.symbol == dividend.symbol)) {
    final exDate = dividend.exDate;
    if (exDate == null) return null;
    final dividendBeforeSplit = _beforeDay(exDate, split.effectiveDate);
    final priceBeforeSplit = _beforeDay(priceDate, split.effectiveDate);
    if (dividendBeforeSplit && !priceBeforeSplit) {
      amount /= split.newSharesPerOldShare;
    } else if (!dividendBeforeSplit && priceBeforeSplit) {
      amount *= split.newSharesPerOldShare;
    }
  }
  return amount;
}

bool _beforeDay(DateTime day, DateTime boundary) =>
    DateTime.utc(day.year, day.month, day.day).isBefore(DateTime.utc(boundary.year, boundary.month, boundary.day));

/// Les montants Sika de Sonatel sont diffusés sur la base post-fractionnement.
double? estimatedDividendOnPriceBasis(String symbol, double? estimate, DateTime? priceDate) {
  if (estimate == null || priceDate == null) return null;
  var amount = estimate;
  for (final split in _verifiedSplits.where((s) => s.symbol == symbol)) {
    if (_beforeDay(priceDate, split.effectiveDate)) amount *= split.newSharesPerOldShare;
  }
  return amount;
}
