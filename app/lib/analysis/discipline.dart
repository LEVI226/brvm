import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Principes communs aux traders interviewés par Jack D. Schwager
/// (« Market Wizards », 1989, chapitre « Final Word ») — reformulés et
/// adaptés à la BRVM. Ce ne sont pas des citations.
class Principle {
  final String emoji, title, idea, brvm;
  const Principle(this.emoji, this.title, this.idea, this.brvm);
}

const marketWizardsPrinciples = [
  Principle(
    '🔥',
    'La motivation',
    'Les meilleurs veulent réellement réussir et persévèrent malgré les obstacles.',
    'Fixe-toi un objectif écrit (ex. revenu en dividendes visé) et suis-le dans le simulateur de projection.',
  ),
  Principle(
    '🧭',
    'La confiance dans sa méthode',
    'Ils sont convaincus de gagner sur le long terme parce qu\'ils maîtrisent leur approche.',
    'Teste ta méthode dans le portefeuille virtuel et le backtest avant d\'engager du vrai argent.',
  ),
  Principle(
    '📐',
    'Une méthode, et la discipline',
    'Chacun a trouvé une approche qui lui correspond et s\'y tient. « Discipline » est le mot le plus cité.',
    'Écris ton plan (entrée, stop, objectif) AVANT chaque ordre — l\'app te le demande.',
  ),
  Principle(
    '⏱️',
    'Le sérieux',
    'Ils consacrent beaucoup de temps à l\'analyse et à la préparation.',
    'Lis le BOC, les avis et les communiqués de tes titres (onglet Actus) avant d\'agir.',
  ),
  Principle(
    '🛡️',
    'Le contrôle du risque',
    'Une gestion du risque stricte est au cœur de presque toutes leurs stratégies.',
    'Risque max 1 à 2 % du capital par position ; taille calculée depuis ton stop, pas depuis ton enthousiasme.',
  ),
  Principle(
    '🧘',
    'La patience',
    'Attendre que la bonne opportunité se présente plutôt que de forcer les trades.',
    'Utilise la wishlist : prix cible + alerte. N\'achète que dans ta zone d\'achat.',
  ),
  Principle(
    '🐺',
    'L\'indépendance',
    'Agir indépendamment de la foule est un point souvent souligné.',
    'Méfie-toi des titres à +7,5 % avec un buzz record : c\'est souvent la foule qui achète.',
  ),
  Principle(
    '📉',
    'Accepter de perdre',
    'Les pertes font partie du jeu ; l\'essentiel est qu\'elles restent petites.',
    'Accepte la perte max avant d\'acheter. Coupe au stop, sans renégocier.',
  ),
  Principle(
    '❤️',
    'Aimer ce qu\'on fait',
    'Tous aiment profondément leur activité.',
    'Tiens ton journal : revois tes trades chaque mois pour apprendre.',
  ),
];

/// Plan de trade attaché à un ordre (journal).
class TradePlan {
  final String id; // id de la transaction
  final String symbol;
  final DateTime date;
  final double entry, stop, target, qty;
  final String thesis;
  final int disciplineScore;
  final bool virtual;
  TradePlan({
    required this.id,
    required this.symbol,
    required this.date,
    required this.entry,
    required this.stop,
    required this.target,
    required this.qty,
    this.thesis = '',
    required this.disciplineScore,
    required this.virtual,
  });

  double get riskAmount => max(0, (entry - stop) * qty);
  double get rewardRisk => entry - stop <= 0 ? 0 : (target - entry) / (entry - stop);

  /// Statut au cours actuel.
  String status(double? price) {
    if (price == null) return 'Cours inconnu';
    if (price <= stop) return 'Stop touché — sortir';
    if (price >= target) return 'Objectif atteint';
    return 'En cours (${((price / entry - 1) * 100).toStringAsFixed(1)} %)';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    's': symbol,
    'd': date.toIso8601String(),
    'e': entry,
    'st': stop,
    't': target,
    'q': qty,
    'th': thesis,
    'ds': disciplineScore,
    'v': virtual,
  };
  factory TradePlan.fromJson(Map<String, dynamic> j) => TradePlan(
    id: j['id'],
    symbol: j['s'],
    date: DateTime.parse(j['d']),
    entry: (j['e'] as num).toDouble(),
    stop: (j['st'] as num).toDouble(),
    target: (j['t'] as num).toDouble(),
    qty: (j['q'] as num).toDouble(),
    thesis: j['th'] ?? '',
    disciplineScore: j['ds'] ?? 0,
    virtual: j['v'] ?? true,
  );
}

class JournalStore extends ChangeNotifier {
  JournalStore._();
  static final JournalStore instance = JournalStore._();
  final List<TradePlan> plans = [];
  double riskPct = 1.0; // risque par trade (% du capital)

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    plans
      ..clear()
      ..addAll((jsonDecode(p.getString('journal') ?? '[]') as List).map((e) => TradePlan.fromJson(e)));
    riskPct = p.getDouble('risk_pct') ?? 1.0;
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('journal', jsonEncode(plans.map((e) => e.toJson()).toList()));
    await p.setDouble('risk_pct', riskPct);
    notifyListeners();
  }

  Future<void> add(TradePlan t) async {
    plans.insert(0, t);
    await _save();
  }

  Future<void> remove(String id) async {
    plans.removeWhere((e) => e.id == id);
    await _save();
  }

  Future<void> setRisk(double v) async {
    riskPct = v;
    await _save();
  }
}

/// Taille de position à risque fixe + contrôles BRVM.
class PositionSizing {
  final int qty;
  final double amount, riskAmount, pctOfCapital, stopDistancePct;
  final List<String> warnings;
  PositionSizing(this.qty, this.amount, this.riskAmount, this.pctOfCapital, this.stopDistancePct, this.warnings);

  static PositionSizing compute({
    required double capital,
    required double riskPct,
    required double entry,
    required double stop,
    double feePct = 1.0,
    double? avgVolume20,
    double maxPositionPct = 20,
  }) {
    final w = <String>[];
    if (entry <= 0 || stop <= 0 || stop >= entry || capital <= 0) {
      return PositionSizing(0, 0, 0, 0, 0, ['Le stop doit être sous le prix d\'entrée.']);
    }
    final perShare = entry - stop + entry * feePct / 100 * 2; // perte + frais aller/retour
    final riskBudget = capital * riskPct / 100;
    var q = (riskBudget / perShare).floor();
    final maxByCap = (capital * maxPositionPct / 100 / entry).floor();
    if (q > maxByCap) {
      q = maxByCap;
      w.add('Plafonné à $maxPositionPct % du capital (concentration).');
    }
    final dist = (1 - stop / entry) * 100;
    if (dist < 3)
      w.add('Stop très serré (${dist.toStringAsFixed(1)} %) : sur la BRVM un titre peu liquide peut le toucher par simple bruit.');
    if (dist > 7.5)
      w.add(
        'Stop à ${dist.toStringAsFixed(1)} % : au-delà de la limite quotidienne de ±7,5 %, il peut falloir plusieurs séances pour sortir.',
      );
    if (avgVolume20 != null && avgVolume20 > 0 && q > avgVolume20 * 0.2) {
      w.add('Ta quantité dépasse 20 % du volume moyen quotidien (${avgVolume20.toStringAsFixed(0)}) : entrée et sortie lentes.');
    }
    return PositionSizing(q, q * entry, q * perShare, q * entry / capital * 100, dist, w);
  }
}

/// Checklist « Market Wizards » avant un achat. Renvoie score 0..100 + rappels.
class PreTradeCheck {
  final int score;
  final List<String> ok, ko;
  PreTradeCheck(this.score, this.ok, this.ko);

  static PreTradeCheck evaluate({
    required double entry,
    double? stop,
    double? target,
    required double amount,
    required double capital,
    required double riskPct,
    double? dayChangePct,
    double? wishTarget,
    int? buzz7d,
    int? buzzPrev7d,
    bool hasThesis = false,
  }) {
    final ok = <String>[], ko = <String>[];
    var s = 0;
    if (stop != null && stop > 0 && stop < entry) {
      s += 25;
      ok.add('Stop défini à ${stop.toStringAsFixed(0)} (${((1 - stop / entry) * 100).toStringAsFixed(1)} %)');
      final risk = (entry - stop) / entry * amount;
      if (capital > 0 && risk / capital * 100 <= riskPct * 1.05) {
        s += 20;
        ok.add('Risque ${(risk / capital * 100).toStringAsFixed(2)} % du capital ≤ $riskPct %');
      } else {
        ko.add('Risque ${(risk / max(capital, 1) * 100).toStringAsFixed(2)} % du capital > $riskPct % — réduis la quantité');
      }
    } else {
      ko.add('Aucun stop : « contrôle du risque » non respecté');
    }
    if (target != null && stop != null && target > entry && stop < entry) {
      final rr = (target - entry) / (entry - stop);
      if (rr >= 2) {
        s += 15;
        ok.add('Ratio gain/risque ${rr.toStringAsFixed(1)} ≥ 2');
      } else {
        ko.add('Ratio gain/risque ${rr.toStringAsFixed(1)} < 2');
      }
    } else {
      ko.add('Pas d\'objectif chiffré');
    }
    if (hasThesis) {
      s += 10;
      ok.add('Thèse écrite');
    } else {
      ko.add('Pas de thèse écrite (pourquoi ce titre, maintenant ?)');
    }
    if (dayChangePct != null && dayChangePct >= 5) {
      ko.add('Le titre a déjà pris ${dayChangePct.toStringAsFixed(1)} % aujourd\'hui : achètes-tu avec la foule ?');
    } else {
      s += 10;
    }
    if (buzz7d != null && buzzPrev7d != null && buzz7d >= 5 && buzz7d >= 3 * max(buzzPrev7d, 1)) {
      ko.add('Buzz médiatique ×${(buzz7d / max(buzzPrev7d, 1)).toStringAsFixed(0)} en 7 jours : prudence, indépendance d\'esprit');
    } else {
      s += 5;
    }
    if (wishTarget != null) {
      if (entry <= wishTarget * 1.01) {
        s += 15;
        ok.add('Prix dans ta zone d\'achat (cible ${wishTarget.toStringAsFixed(0)}) : patience respectée');
      } else {
        ko.add('Au-dessus de ta cible wishlist (${wishTarget.toStringAsFixed(0)}) : patience ?');
      }
    } else {
      s += 5;
    }
    return PreTradeCheck(min(100, s), ok, ko);
  }
}
