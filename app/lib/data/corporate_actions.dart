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
double? officialDividendOnPriceBasis(Dividend dividend, DateTime priceDate) {
  final published = dividend.netAmount;
  if (published == null) return null;
  var amount = published;
  for (final split in _verifiedSplits.where((s) => s.symbol == dividend.symbol)) {
    final exDate = dividend.exDate;
    if (exDate == null) {
      if (!priceDate.isBefore(split.effectiveDate)) return null;
      continue;
    }
    final dividendBeforeSplit = exDate.isBefore(split.effectiveDate);
    final priceBeforeSplit = priceDate.isBefore(split.effectiveDate);
    if (dividendBeforeSplit && !priceBeforeSplit) {
      amount /= split.newSharesPerOldShare;
    } else if (!dividendBeforeSplit && priceBeforeSplit) {
      amount *= split.newSharesPerOldShare;
    }
  }
  return amount;
}
