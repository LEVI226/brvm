import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum TxType { depot, retrait, achat, vente, dividende }

const txLabels = {
  TxType.depot: 'Dépôt',
  TxType.retrait: 'Retrait',
  TxType.achat: 'Achat',
  TxType.vente: 'Vente',
  TxType.dividende: 'Dividende',
};

class Tx {
  final String id;
  final TxType type;
  final DateTime date;
  final String symbol; // vide pour dépôt / retrait
  final double qty;
  final double price; // prix unitaire ; montant total pour dépôt/retrait/dividende
  final double fees;
  Tx({required this.id, required this.type, required this.date, this.symbol = '', this.qty = 0, required this.price, this.fees = 0});

  double get gross => (type == TxType.achat || type == TxType.vente) ? qty * price : price;

  Map<String, dynamic> toJson() => {'id': id, 't': type.name, 'd': date.toIso8601String(), 's': symbol, 'q': qty, 'p': price, 'f': fees};
  factory Tx.fromJson(Map<String, dynamic> j) => Tx(
    id: j['id'],
    type: TxType.values.byName(j['t']),
    date: DateTime.parse(j['d']),
    symbol: j['s'] ?? '',
    qty: (j['q'] as num).toDouble(),
    price: (j['p'] as num).toDouble(),
    fees: (j['f'] as num).toDouble(),
  );
}

class Position {
  final String symbol;
  double qty = 0;
  double cost = 0; // coût total (frais inclus) des titres détenus
  double realized = 0;
  double dividends = 0;
  Position(this.symbol);
  double get pru => qty == 0 ? 0 : cost / qty;
}

/// Incohérence détectée dans l'historique (vente > détenu, liquidités < 0…).
class TxIssue {
  final DateTime date;
  final String symbol;
  final String message;
  final String? txId;
  const TxIssue(this.date, this.symbol, this.message, [this.txId]);
}

String _d(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String _q(double q) => q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(2);
String _held(double q) => q <= 1e-9 ? 'aucune détenue' : '${_q(q)} détenue${q > 1 ? 's' : ''}';

class PortfolioSummary {
  final Map<String, Position> positions;
  final double cash, netDeposits, realized, dividends, fees;
  final List<TxIssue> issues;
  PortfolioSummary(this.positions, this.cash, this.netDeposits, this.realized, this.dividends, this.fees, [this.issues = const []]);

  double marketValue(Map<String, double> prices) => positions.values.fold(0.0, (s, p) => s + p.qty * (prices[p.symbol] ?? p.pru));
  double unrealized(Map<String, double> prices) => positions.values.fold(0.0, (s, p) => s + p.qty * (prices[p.symbol] ?? p.pru) - p.cost);
  double totalValue(Map<String, double> prices) => marketValue(prices) + cash;

  /// Gain réel = valeur totale – apports nets (la trésorerie ne gonfle pas la perf).
  double totalGain(Map<String, double> prices) => totalValue(prices) - netDeposits;
}

class Alert {
  final String symbol;
  final double price;
  final bool above;
  Alert(this.symbol, this.price, this.above);
  Map<String, dynamic> toJson() => {'s': symbol, 'p': price, 'a': above};
  factory Alert.fromJson(Map<String, dynamic> j) => Alert(j['s'], (j['p'] as num).toDouble(), j['a']);
}

/// Titre que je veux acheter : prix cible, budget, priorité, note.
class WishItem {
  final String symbol;
  double targetPrice;
  double budget;
  int priority; // 1 haute, 2 moyenne, 3 basse
  String note;
  final DateTime added;
  // plan d'achat (parcours « Préparer un achat ») — optionnels, rétro-compatibles
  double? stop, objective;
  WishItem(this.symbol, this.targetPrice, this.budget, {this.priority = 2, this.note = '', DateTime? added, this.stop, this.objective})
    : added = added ?? DateTime.now();
  Map<String, dynamic> toJson() => {
    's': symbol,
    't': targetPrice,
    'b': budget,
    'p': priority,
    'n': note,
    'a': added.toIso8601String(),
    if (stop != null) 'st': stop,
    if (objective != null) 'o': objective,
  };
  factory WishItem.fromJson(Map<String, dynamic> j) => WishItem(
    j['s'],
    (j['t'] as num).toDouble(),
    (j['b'] as num).toDouble(),
    priority: j['p'] ?? 2,
    note: j['n'] ?? '',
    added: DateTime.tryParse(j['a'] ?? ''),
    stop: (j['st'] as num?)?.toDouble(),
    objective: (j['o'] as num?)?.toDouble(),
  );
}

class PortfolioStore extends ChangeNotifier {
  PortfolioStore._(this.prefix, this.label);

  /// Portefeuille réel (+ watchlist, wishlist, alertes).
  static final PortfolioStore instance = PortfolioStore._('', 'Réel');

  /// Portefeuille virtuel du simulateur (argent fictif).
  static final PortfolioStore virtual = PortfolioStore._('v_', 'Virtuel');

  final String prefix, label;
  final List<Tx> txs = [];
  final List<String> watchlist = [];
  final List<Alert> alerts = [];
  final List<WishItem> wishlist = [];

  /// frais de courtage simulés (% du montant) pour le portefeuille virtuel
  double feePct = 1.0;

  bool get isVirtual => prefix.isNotEmpty;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    txs
      ..clear()
      ..addAll(((jsonDecode(p.getString('${prefix}txs') ?? '[]')) as List).map((e) => Tx.fromJson(e)));
    watchlist
      ..clear()
      ..addAll(p.getStringList('${prefix}watchlist') ?? []);
    alerts
      ..clear()
      ..addAll(((jsonDecode(p.getString('${prefix}alerts') ?? '[]')) as List).map((e) => Alert.fromJson(e)));
    wishlist
      ..clear()
      ..addAll(((jsonDecode(p.getString('${prefix}wishlist') ?? '[]')) as List).map((e) => WishItem.fromJson(e)));
    feePct = p.getDouble('${prefix}feepct') ?? 1.0;
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('${prefix}txs', jsonEncode(txs.map((t) => t.toJson()).toList()));
    await p.setStringList('${prefix}watchlist', watchlist);
    await p.setString('${prefix}alerts', jsonEncode(alerts.map((a) => a.toJson()).toList()));
    await p.setString('${prefix}wishlist', jsonEncode(wishlist.map((a) => a.toJson()).toList()));
    await p.setDouble('${prefix}feepct', feePct);
    notifyListeners();
  }

  Future<void> saveWish(WishItem w) async {
    wishlist.removeWhere((e) => e.symbol == w.symbol);
    wishlist.add(w);
    await _save();
  }

  Future<void> removeWish(String s) async {
    wishlist.removeWhere((e) => e.symbol == s);
    await _save();
  }

  Future<void> setFeePct(double v) async {
    feePct = v;
    await _save();
  }

  /// Simulateur : réinitialise le portefeuille virtuel avec un capital fictif.
  Future<void> resetVirtual(double capital) async {
    txs
      ..clear()
      ..add(Tx(id: 'init', type: TxType.depot, date: DateTime.now(), price: capital));
    await _save();
  }

  /// Ordre au marché simulé ; renvoie un message d'erreur ou null.
  Future<String?> simulateOrder(String sym, double qty, double price, {required bool buy}) async {
    final fees = qty * price * feePct / 100;
    final s = summary();
    if (buy && qty * price + fees > s.cash + 1e-6) {
      return 'Liquidités insuffisantes (${s.cash.toStringAsFixed(0)} FCFA dispo, ${(qty * price + fees).toStringAsFixed(0)} requis)';
    }
    if (!buy && (s.positions[sym]?.qty ?? 0) < qty) return 'Quantité détenue insuffisante';
    await addTx(
      Tx(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        type: buy ? TxType.achat : TxType.vente,
        date: DateTime.now(),
        symbol: sym,
        qty: qty,
        price: price,
        fees: fees,
      ),
    );
    return null;
  }

  Future<void> addTx(Tx t) async {
    txs.add(t);
    txs.sort((a, b) => a.date.compareTo(b.date));
    await _save();
  }

  Future<void> removeTx(String id) async {
    txs.removeWhere((t) => t.id == id);
    await _save();
  }

  Future<void> toggleWatch(String s) async {
    watchlist.contains(s) ? watchlist.remove(s) : watchlist.add(s);
    await _save();
  }

  /// Appelé à la 1re alerte créée (branché dans main) : moment clair pour
  /// demander l'autorisation des notifications.
  static Future<void> Function()? onFirstAlert;

  Future<void> addAlert(Alert a) async {
    final first = alerts.isEmpty;
    alerts.add(a);
    await _save();
    if (first) await onFirstAlert?.call();
  }

  Future<void> removeAlert(Alert a) async {
    alerts.remove(a);
    await _save();
  }

  List<String> triggeredAlerts(Map<String, double> prices) => [
    for (final a in alerts)
      if (prices[a.symbol] != null && (a.above ? prices[a.symbol]! >= a.price : prices[a.symbol]! <= a.price))
        '${a.symbol} ${a.above ? '≥' : '≤'} ${a.price.toStringAsFixed(0)} (cours ${prices[a.symbol]!.toStringAsFixed(0)})',
  ];

  String exportJson() => jsonEncode({
    'txs': txs.map((t) => t.toJson()).toList(),
    'watchlist': watchlist,
    'alerts': alerts.map((a) => a.toJson()).toList(),
    'wishlist': wishlist.map((a) => a.toJson()).toList(),
  });

  Future<void> importJson(String s) async {
    final j = jsonDecode(s);
    txs
      ..clear()
      ..addAll((j['txs'] as List).map((e) => Tx.fromJson(e)));
    watchlist
      ..clear()
      ..addAll(List<String>.from(j['watchlist'] ?? []));
    alerts
      ..clear()
      ..addAll(((j['alerts'] ?? []) as List).map((e) => Alert.fromJson(e)));
    wishlist
      ..clear()
      ..addAll(((j['wishlist'] ?? []) as List).map((e) => WishItem.fromJson(e)));
    await _save();
  }

  PortfolioSummary summary() => computeSummary(txs);

  static PortfolioSummary computeSummary(List<Tx> txs) {
    final pos = <String, Position>{};
    final issues = <TxIssue>[];
    double cash = 0, dep = 0, realized = 0, divs = 0, fees = 0;
    var cashFlagged = false;
    final ordered = [...txs]..sort((a, b) => a.date.compareTo(b.date));
    for (final t in ordered) {
      fees += t.fees;
      switch (t.type) {
        case TxType.depot:
          cash += t.price - t.fees;
          dep += t.price;
        case TxType.retrait:
          cash -= t.price + t.fees;
          dep -= t.price;
        case TxType.achat:
          final p = pos.putIfAbsent(t.symbol, () => Position(t.symbol));
          p.qty += t.qty;
          p.cost += t.qty * t.price + t.fees;
          cash -= t.qty * t.price + t.fees;
        case TxType.vente:
          final p = pos.putIfAbsent(t.symbol, () => Position(t.symbol));
          // On ne peut vendre que ce qu'on détient : seule la quantité détenue est créditée.
          final q = t.qty > p.qty ? p.qty : t.qty;
          if (t.qty > p.qty + 1e-9) {
            issues.add(
              TxIssue(
                t.date,
                t.symbol,
                'Vente de ${_q(t.qty)} ${t.symbol} le ${_d(t.date)} alors que ${_held(p.qty)} à cette date : '
                '${q > 0 ? 'seules ${_q(q)} sont comptées' : 'vente ignorée'}. Corrige la quantité ou ajoute l\'achat manquant.',
                t.id,
              ),
            );
          }
          if (q > 0) {
            final costOut = p.pru * q;
            final proceeds = q * t.price - t.fees;
            p.realized += proceeds - costOut;
            realized += proceeds - costOut;
            p.qty -= q;
            p.cost -= costOut;
            cash += proceeds;
          }
        case TxType.dividende:
          final p = pos.putIfAbsent(t.symbol, () => Position(t.symbol));
          p.dividends += t.price - t.fees;
          divs += t.price - t.fees;
          cash += t.price - t.fees;
      }
      if (cash < -0.5 && !cashFlagged) {
        cashFlagged = true; // signalé une seule fois, à la 1re opération fautive
        issues.add(
          TxIssue(
            t.date,
            t.symbol,
            'Liquidités négatives après ${txLabels[t.type]!.toLowerCase()} du ${_d(t.date)} : il manque un dépôt avant cette date.',
            t.id,
          ),
        );
      }
    }
    pos.removeWhere((k, p) => p.qty <= 1e-9 && p.realized == 0 && p.dividends == 0);
    return PortfolioSummary(pos, cash, dep, realized, divs, fees, issues);
  }

  /// Contrôle à la saisie : renvoie un message si [t] rend l'historique incohérent
  /// (en tenant compte des opérations ultérieures déjà saisies), sinon null.
  static String? checkTx(List<Tx> txs, Tx t) {
    if (t.type == TxType.vente) {
      double held = 0;
      for (final x in txs) {
        if (x.symbol != t.symbol || x.date.isAfter(t.date)) continue;
        if (x.type == TxType.achat) held += x.qty;
        if (x.type == TxType.vente) held -= x.qty;
      }
      if (t.qty > held + 1e-9) {
        return 'Tu vends ${_q(t.qty)} ${t.symbol} le ${_d(t.date)}, mais ${_held(held)} à cette date.';
      }
    }
    final before = computeSummary(txs).issues.length;
    final after = computeSummary([...txs, t]).issues;
    if (after.length > before) return after.last.message;
    return null;
  }
}
