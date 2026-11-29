import '../data/models.dart';
import 'indicators.dart';

/// Analyse 100 % locale, sans IA : règles transparentes qui transforment les
/// indicateurs en lecture en français + verdict indicatif.
class AutoAnalysis {
  final String verdict; // Favorable / Plutôt favorable / Neutre / Prudence / Défavorable
  final int score;
  final List<String> positives, negatives, watch;

  /// Score quantitatif de départ (tendance, momentum, RSI…) avant les ajustements
  /// dividende / liquidité : explique l'écart entre les deux notes de la fiche.
  final int base;
  AutoAnalysis(this.verdict, this.score, this.positives, this.negatives, this.watch, [this.base = 0]);

  String get explain {
    final d = score - base;
    if (d == 0) return 'Égal au score quantitatif ($base) : aucun ajustement dividende ou liquidité.';
    return 'Score quantitatif $base ${d > 0 ? '+' : '−'} ${d.abs()} pt${d.abs() > 1 ? 's' : ''} '
        '(dividende, régularité, liquidité) = $score.';
  }

  static AutoAnalysis build(Indicators i, {DividendHistory? dh, double? marketMedianYield, Quote? q}) {
    final pos = <String>[], neg = <String>[], watch = <String>[];
    var s = i.score.toDouble();

    // Tendance
    if (i.sma50 != null && i.sma200 != null) {
      if (i.last > i.sma50! && i.sma50! > i.sma200!) {
        pos.add('Tendance haussière alignée (cours > MM50 > MM200).');
      } else if (i.last < i.sma50! && i.sma50! < i.sma200!) {
        neg.add('Tendance baissière alignée (cours < MM50 < MM200).');
      } else if (i.last > i.sma200!) {
        watch.add(
          'Long terme haussier mais repli à moyen terme : attendre un retour au-dessus de la MM50 (${i.sma50!.toStringAsFixed(0)}).',
        );
      } else {
        watch.add('Sous la MM200 (${i.sma200!.toStringAsFixed(0)}) : tendance de fond fragile.');
      }
    }
    // Momentum
    if (i.perf1y != null) {
      (i.perf1y! > 15
              ? pos
              : i.perf1y! < -10
              ? neg
              : watch)
          .add('Performance sur 1 an : ${i.perf1y!.toStringAsFixed(1)} %.');
    }
    // RSI
    if (i.rsi14 != null) {
      if (i.rsi14! < 30) watch.add('RSI ${i.rsi14!.toStringAsFixed(0)} : survente, rebond technique possible mais pas garanti.');
      if (i.rsi14! > 70) watch.add('RSI ${i.rsi14!.toStringAsFixed(0)} : surachat, risque de consolidation à court terme.');
    }
    // Position dans le range 52 semaines
    if (i.high52 != null && i.low52 != null && i.high52! > i.low52!) {
      final r = (i.last - i.low52!) / (i.high52! - i.low52!) * 100;
      if (r < 25) {
        pos.add('Proche du plus bas 52 semaines (${r.toStringAsFixed(0)} % du range) : prix d\'entrée historiquement bas.');
      } else if (r > 85) {
        watch.add('Proche du plus haut 52 semaines (${r.toStringAsFixed(0)} % du range).');
      }
    }
    // Dividende
    final y = i.divYield ?? (dh?.yieldPct.values.whereType<double>().lastOrNull);
    if (y != null) {
      final med = marketMedianYield;
      if (y >= 7) {
        pos.add('Rendement élevé : ${y.toStringAsFixed(1)} %${med != null ? ' (médiane cote ${med.toStringAsFixed(1)} %)' : ''}.');
        s += 4;
      } else if (y < 3) {
        neg.add('Rendement faible : ${y.toStringAsFixed(1)} %.');
      } else {
        watch.add('Rendement ${y.toStringAsFixed(1)} %${med != null ? ' vs médiane ${med.toStringAsFixed(1)} %' : ''}.');
      }
    } else {
      neg.add('Pas de dividende récent identifié.');
    }
    if (dh != null) {
      if (dh.paidYears >= 4) {
        pos.add('Dividende versé ${dh.paidYears} années sur ${dh.amount.length} (régularité).');
        s += 3;
      } else if (dh.paidYears <= 1) {
        neg.add('Historique de dividende irrégulier (${dh.paidYears}/${dh.amount.length} ans).');
        s -= 4;
      }
      final g = dh.growth;
      if (g != null) {
        if (g > 5) {
          pos.add('Dividende en croissance : +${g.toStringAsFixed(1)} %/an.');
          s += 3;
        } else if (g < -5) {
          neg.add('Dividende en baisse : ${g.toStringAsFixed(1)} %/an.');
          s -= 3;
        }
      }
    }
    // Risque / liquidité
    if (i.volAnn != null && i.volAnn! > 35) neg.add('Volatilité élevée (${i.volAnn!.toStringAsFixed(0)} %/an) : dimensionner petit.');
    if (i.maxDrawdown != null && i.maxDrawdown! < -40) {
      neg.add('A déjà perdu ${i.maxDrawdown!.abs().toStringAsFixed(0)} % depuis un sommet sur la période.');
    }
    if (i.avgVolume20 < 500) {
      neg.add('Liquidité faible (~${i.avgVolume20.toStringAsFixed(0)} titres/jour) : ordres à cours limité, sortie difficile.');
      s -= 5;
    }
    if (q != null && q.changePct.abs() >= 7) watch.add('Variation du jour proche de la limite BRVM (±7,5 %).');

    final sc = s.round().clamp(0, 100);
    final v = sc >= 70
        ? 'Favorable'
        : sc >= 58
        ? 'Plutôt favorable'
        : sc >= 45
        ? 'Neutre'
        : sc >= 35
        ? 'Prudence'
        : 'Défavorable';
    return AutoAnalysis(v, sc, pos, neg, watch, i.score);
  }
}
