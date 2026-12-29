import 'dart:math';

/// Parcours « préparer un achat » : du prix visé au plan chiffré, 100 % local.
///
/// Règle « quel chiffre fait foi » : le dividende officiel BRVM (avis) prime ;
/// à défaut une estimation (Sika Finance) affichée « estimé » ; sinon « indisponible ».
enum FigureSource { official, estimated, unavailable }

const figureLabels = {FigureSource.official: 'avis BRVM', FigureSource.estimated: 'estimé', FigureSource.unavailable: 'indisponible'};

class BuyPlan {
  final double entry; // prix limite visé
  final int qty;
  final double gross, fees, total;
  final double? stop, target;
  final double? riskAmount, riskPctCapital, rewardRisk;
  final double? yieldAtEntry; // % au prix visé
  final FigureSource dividendSource;
  final double? vsLastPct; // écart prix visé / dernier cours (%)
  final List<String> warnings;
  final List<String> errors; // bloquants : le plan ne peut pas être enregistré

  BuyPlan._(
    this.entry,
    this.qty,
    this.gross,
    this.fees,
    this.total,
    this.stop,
    this.target,
    this.riskAmount,
    this.riskPctCapital,
    this.rewardRisk,
    this.yieldAtEntry,
    this.dividendSource,
    this.vsLastPct,
    this.warnings,
    this.errors,
  );

  bool get ok => errors.isEmpty;

  /// Comparaison historique uniquement. Aucun carnet vendeur dans ce flux.
  bool get thresholdReached => vsLastPct != null && vsLastPct! >= 0;
  String get thresholdLabel => vsLastPct == null
      ? 'Seuil non évaluable'
      : thresholdReached
      ? 'Seuil atteint'
      : 'Seuil non atteint';
  String get executionLabel => 'Exécution non vérifiable : prix vendeur, quantité disponible et heure de cotation nécessaires.';

  static BuyPlan compute({
    required double lastPrice,
    required double entry,
    required double budget,
    required double feePct,
    double? stop,
    double? target,
    double capital = 0,
    double riskPct = 1,
    double? dividend,
    FigureSource dividendSource = FigureSource.unavailable,
    double? lastSessionVolume,
    double? avgVolume20,
  }) {
    final w = <String>[], e = <String>[];
    if (entry <= 0) e.add('Indique le prix d\'achat visé.');
    if (budget <= 0) e.add('Indique ton budget.');
    final unit = entry * (1 + feePct / 100);
    final qty = entry > 0 && budget > 0 ? (budget / unit).floor() : 0;
    if (entry > 0 && budget > 0 && qty < 1) e.add('Budget trop faible : il faut au moins ${unit.ceil()} FCFA pour 1 titre.');
    final gross = qty * entry, fees = gross * feePct / 100;
    final vs = lastPrice.isFinite && lastPrice > 0 && entry.isFinite && entry > 0 ? (entry / lastPrice - 1) * 100 : null;

    if (stop != null && stop > 0 && stop >= entry) e.add('Le stop doit être sous le prix d\'achat.');
    if (target != null && target > 0 && target <= entry) e.add('L\'objectif doit être au-dessus du prix d\'achat.');

    // BRVM : variation plafonnée à ±7,5 % par séance
    if (vs != null && vs < -7.5) {
      w.add('Prix visé ${vs.toStringAsFixed(1)} % sous le cours : hors limite de séance (±7,5 %), il faudra plusieurs séances de baisse.');
    }

    double? risk, riskPctCap, rr;
    final s = stop != null && stop > 0 && stop < entry ? stop : null;
    final t = target != null && target > entry ? target : null;
    if (s != null && qty > 0) {
      risk = qty * (entry - s) + 2 * fees; // perte + frais aller-retour
      if (capital > 0) {
        riskPctCap = risk / capital * 100;
        if (riskPctCap > riskPct * 1.05) {
          final maxQty = max(0, ((capital * riskPct / 100) / ((entry - s) + 2 * entry * feePct / 100)).floor());
          w.add('Risque ${riskPctCap.toStringAsFixed(1)} % du capital > $riskPct % : vise $maxQty titres au plus.');
        }
      }
      if ((1 - s / entry) * 100 > 7.5) w.add('Stop à plus de 7,5 % : la sortie peut prendre plusieurs séances.');
    } else if (stop == null || stop <= 0) {
      w.add('Pas de stop : décide maintenant à quel prix tu sors si tu te trompes.');
    }
    if (s != null && t != null) {
      rr = (t - entry) / (entry - s);
      if (rr < 2) w.add('Gain/risque ${rr.toStringAsFixed(1)} < 2 : l\'objectif ne paie pas assez le risque pris.');
    }

    if (lastSessionVolume != null && qty > 0) {
      if (lastSessionVolume <= 0) {
        w.add('Aucun échange à la dernière séance : exécution incertaine.');
      } else if (qty > lastSessionVolume) {
        w.add('$qty titres > volume de la dernière séance (${lastSessionVolume.toStringAsFixed(0)}) : achat étalé sur plusieurs séances.');
      }
    }
    if (avgVolume20 != null && avgVolume20 > 0 && qty > avgVolume20 * .2) {
      w.add('${(qty / avgVolume20 * 100).toStringAsFixed(0)} % du volume moyen quotidien : entrée et sortie lentes.');
    }

    final src = dividend == null || dividend <= 0 ? FigureSource.unavailable : dividendSource;
    final y = src == FigureSource.unavailable || entry <= 0 ? null : dividend! / entry * 100;

    return BuyPlan._(entry, qty, gross, fees, gross + fees, s, t, risk, riskPctCap, rr, y, src, vs, w, e);
  }
}
