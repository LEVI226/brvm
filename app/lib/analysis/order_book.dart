import 'dart:math';

/// Couverture théorique d'une photographie, pas un moteur de marché BRVM.
enum OrderSide { buy, sell }

class BookLevel {
  final double price;
  final int quantity;
  const BookLevel(this.price, this.quantity);
}

class BookSnapshot {
  final String symbol, source;
  final DateTime observedAt;
  final bool demonstration;
  final List<BookLevel> bids, asks;
  BookSnapshot({
    required this.symbol,
    required this.source,
    required this.observedAt,
    required this.demonstration,
    required List<BookLevel> bids,
    required List<BookLevel> asks,
  }) : bids = List.unmodifiable(bids),
       asks = List.unmodifiable(asks);
}

class BookEstimate {
  final int requested, covered;
  final double nominal, fees, cash;
  const BookEstimate(this.requested, this.covered, this.nominal, this.fees, this.cash);
  double? get averagePrice => covered == 0 ? null : nominal / covered;
  int get remaining => requested - covered;
}

BookEstimate estimateBook({
  required BookSnapshot snapshot,
  required OrderSide side,
  required int quantity,
  required double limit,
  required double feePercent,
  required DateTime now,
}) {
  if (quantity <= 0 ||
      quantity > 1000000000 ||
      !limit.isFinite ||
      limit <= 0 ||
      !feePercent.isFinite ||
      feePercent < 0 ||
      feePercent >= 100) {
    throw ArgumentError('Quantité entière positive, prix positif et frais entre 0 et 100 % requis.');
  }
  if (snapshot.symbol.trim().isEmpty || snapshot.source.trim().isEmpty) throw ArgumentError('Provenance manquante.');
  final age = now.toUtc().difference(snapshot.observedAt.toUtc());
  // Politique locale de prudence, pas garantie de fraîcheur ni de remplissage.
  if (!snapshot.demonstration && (age.isNegative || age > const Duration(minutes: 30))) {
    throw ArgumentError('Photographie trop ancienne ou datée dans le futur.');
  }
  for (final level in [...snapshot.bids, ...snapshot.asks]) {
    if (!level.price.isFinite || level.price <= 0 || level.quantity <= 0 || level.quantity > 1000000000) {
      throw ArgumentError('Niveau de carnet invalide.');
    }
  }
  final levels = List<BookLevel>.of(side == OrderSide.buy ? snapshot.asks : snapshot.bids)
    ..sort((a, b) => side == OrderSide.buy ? a.price.compareTo(b.price) : b.price.compareTo(a.price));
  var covered = 0;
  var nominal = 0.0;
  for (final l in levels) {
    if (side == OrderSide.buy ? l.price > limit : l.price < limit) break;
    final take = min(quantity - covered, l.quantity);
    covered += take;
    nominal += take * l.price;
    if (covered == quantity) break;
  }
  final fees = nominal * feePercent / 100;
  final cash = side == OrderSide.buy ? nominal + fees : nominal - fees;
  if (!nominal.isFinite || !fees.isFinite || !cash.isFinite) throw ArgumentError('Montant trop élevé.');
  return BookEstimate(quantity, covered, nominal, fees, cash);
}
