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

  /// Sommes limitées aux lignes ouvertes disposant d'un cours fiable.
  /// Les positions non couvertes ne sont ni vendues à zéro, ni évaluées au PRU.
  Iterable<Position> covered(Map<String, double> prices) => positions.values.where((p) {
    final px = prices[p.symbol];
    return p.qty > 0 && px != null && px.isFinite && px > 0;
  });

  double marketValue(Map<String, double> prices) => covered(prices).fold(0.0, (s, p) => s + p.qty * prices[p.symbol]!);
  double unrealized(Map<String, double> prices) => covered(prices).fold(0.0, (s, p) => s + p.qty * prices[p.symbol]! - p.cost);
  double totalValue(Map<String, double> prices) => marketValue(prices) + cash;

  /// Gains acquis + latents couverts seulement. Ne pas afficher comme un
  /// rendement global si une partie du portefeuille n'est pas valorisée.
  double totalGain(Map<String, double> prices) =>
      cash - netDeposits + positions.values.fold(0.0, (s, p) => s + p.cost) + unrealized(prices);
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

/// Copie de travail isolée du portefeuille actif. Une ligne invalide ou
/// dupliquée interdit le remplacement intégral (pas d'import silencieux partiel).
class PortfolioImport {
  final List<Tx> _txs = [];
  final List<String> _watchlist = [];
  final List<Alert> _alerts = [];
  final List<WishItem> _wishlist = [];
  final List<String> anomalies = [];
  final List<String> duplicates = [];
  final Map<String, int> counts = {};
  Iterable<Tx> get transactions => _txs;
  bool get valid => anomalies.isEmpty && duplicates.isEmpty;

  static bool _symbol(String s) => s.trim().isNotEmpty && s.trim() == s;
  static bool _positive(double n) => n.isFinite && n > 0;

  // DateTime.parse normalise silencieusement le 30 février et 25 h.
  static bool _date(String text) {
    final match = RegExp(r'^(\d{4})-(\d\d)-(\d\d)(?:T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,6})?Z?)?$').firstMatch(text);
    if (match == null) return false;
    final date = DateTime.tryParse(text);
    return date != null && date.month == int.parse(match[2]!) && date.day == int.parse(match[3]!);
  }

  PortfolioImport._(String text) {
    final dynamic data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      anomalies.add('JSON illisible.');
      return;
    }
    if (data is! Map<String, dynamic>) {
      anomalies.add('Objet JSON attendu.');
      return;
    }
    void rows<T>(String key, String label, List<T> target, T Function(dynamic) decode, Object Function(T) identity) {
      final list = data[key];
      if (list is! List) {
        anomalies.add('$label : liste absente ou invalide.');
        return;
      }
      counts[label] = list.length;
      final seen = <Object>{};
      for (final (index, row) in list.indexed) {
        final line = '$label · ligne ${index + 1}';
        try {
          final value = decode(row);
          if (!seen.add(identity(value))) {
            duplicates.add(line);
          } else {
            target.add(value);
          }
        } on FormatException catch (e) {
          anomalies.add('$line : ${e.message}');
        } on TypeError {
          anomalies.add('$line : champ absent ou de type incorrect.');
        } on ArgumentError {
          anomalies.add('$line : valeur inconnue.');
        }
      }
    }

    rows<Tx>('txs', 'Opérations', _txs, (j) {
      if (j is! Map<String, dynamic> || !_date(j['d'])) throw const FormatException('Date invalide.');
      final t = Tx.fromJson(j);
      final trade = t.type == TxType.achat || t.type == TxType.vente;
      if (t.id.trim().isEmpty || t.id.trim() != t.id) throw const FormatException('Identifiant invalide.');
      if ((trade || t.type == TxType.dividende) ? !_symbol(t.symbol) : t.symbol.isNotEmpty) throw const FormatException('Titre invalide.');
      if (trade ? !_positive(t.qty) : t.qty != 0) throw const FormatException('Quantité invalide.');
      if (!_positive(t.price) || !t.fees.isFinite || t.fees < 0 || !(t.gross + t.fees).isFinite) {
        throw const FormatException('Montant ou frais invalides.');
      }
      return t;
    }, (t) => t.id);
    rows<String>('watchlist', 'Favoris', _watchlist, (s) {
      if (!_symbol(s)) throw const FormatException('Titre invalide.');
      return s;
    }, (s) => s);
    rows<Alert>('alerts', 'Alertes', _alerts, (j) {
      final a = Alert.fromJson(j);
      if (!_symbol(a.symbol) || !_positive(a.price)) throw const FormatException('Titre ou seuil invalide.');
      return a;
    }, (a) => (a.symbol, a.price, a.above));
    rows<WishItem>('wishlist', 'Envies', _wishlist, (j) {
      if (j is! Map<String, dynamic> || !_date(j['a'])) throw const FormatException('Date invalide.');
      final w = WishItem.fromJson(j);
      if (!_symbol(w.symbol) ||
          !_positive(w.targetPrice) ||
          !_positive(w.budget) ||
          w.priority < 1 ||
          w.priority > 3 ||
          (w.stop != null && !_positive(w.stop!)) ||
          (w.objective != null && !_positive(w.objective!))) {
        throw const FormatException('Titre, budget, prix ou priorité invalide.');
      }
      return w;
    }, (w) => w.symbol);
    if (!valid) return; // Ne pas déduire une vente à découvert d'un achat illisible.
    mergeSort(_txs, compare: _byDate);
    final summary = PortfolioStore.computeSummary(_txs);
    anomalies.addAll(summary.issues.map((i) => i.message));
    if (![summary.cash, summary.netDeposits, summary.fees, summary.dividends, summary.realized].every((n) => n.isFinite) ||
        summary.positions.values.any((p) => !p.qty.isFinite || !p.cost.isFinite)) {
      anomalies.add('Totaux hors limites.');
    }
  }
}

// Tri stable : à horodatage égal, l'ordre de saisie fait foi.
int _byDate(Tx a, Tx b) => a.date.compareTo(b.date);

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
    if (!price.isFinite || price <= 0) return 'Cours indisponible';
    if (!qty.isFinite || qty <= 0 || !(qty * price).isFinite) return 'Quantité invalide';
    final fees = qty * price * feePct / 100;
    if (!fees.isFinite || fees < 0) return 'Frais invalides';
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
    mergeSort(txs, compare: _byDate);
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

  PortfolioImport previewImport(String text) => PortfolioImport._(text);

  Future<void> importJson(String s) async {
    final next = previewImport(s);
    if (!next.valid) throw FormatException(next.anomalies.firstOrNull ?? 'Doublon : ${next.duplicates.first}');
    // Les clés historiques sont aussi lues par le service d'alertes. N'écrire
    // qu'après validation complète, puis publier une seule fois en mémoire.
    final prefs = await SharedPreferences.getInstance();
    final values = <String, Object>{
      '${prefix}txs': jsonEncode(next._txs),
      '${prefix}watchlist': next._watchlist,
      '${prefix}alerts': jsonEncode(next._alerts),
      '${prefix}wishlist': jsonEncode(next._wishlist),
    };
    Future<bool> write(String key, Object? value) => switch (value) {
      null => prefs.remove(key),
      String text => prefs.setString(key, text),
      _ => prefs.setStringList(key, value as List<String>),
    };
    final previous = <String, Object?>{};
    try {
      for (final e in values.entries) {
        previous[e.key] = prefs.get(e.key);
        if (!await write(e.key, e.value)) throw StateError('Écriture impossible.');
      }
    } catch (_) {
      await Future.wait([for (final e in previous.entries) write(e.key, e.value)]);
      rethrow;
    }
    txs
      ..clear()
      ..addAll(next._txs);
    watchlist
      ..clear()
      ..addAll(next._watchlist);
    alerts
      ..clear()
      ..addAll(next._alerts);
    wishlist
      ..clear()
      ..addAll(next._wishlist);
    notifyListeners();
  }

  PortfolioSummary summary() => computeSummary(txs);

  static PortfolioSummary computeSummary(List<Tx> txs) {
    final pos = <String, Position>{};
    final issues = <TxIssue>[];
    double cash = 0, dep = 0, realized = 0, divs = 0, fees = 0;
    var cashFlagged = false;
    final ordered = [...txs];
    mergeSort(ordered, compare: _byDate);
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
