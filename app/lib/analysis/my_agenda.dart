import '../data/models.dart';

/// Une échéance ou une info qui concerne MES titres (favoris, wishlist, positions).
class AgendaItem {
  final String symbol;
  final DateTime? date;
  final String title;
  final String detail;
  final bool official; // avis BRVM / communiqué émetteur, par opposition à presse/estimation
  final bool upcoming; // échéance future (détachement)
  final String? url;
  const AgendaItem(this.symbol, this.date, this.title, this.detail, {this.official = false, this.upcoming = false, this.url});
}

typedef Detach = ({
  String symbol,
  String company,
  DateTime? exDate,
  DateTime? payDate,
  double? amount,
  double? yieldPct,
  String source,
  String? noticeUrl,
});

class MyAgenda {
  /// [names] : symbole → nom de société (pour reconnaître les actus qui ne citent que le nom).
  static List<AgendaItem> build({
    required Set<String> symbols,
    required Map<String, String> names,
    required List<Detach> detachments,
    required List<NewsItem> news,
    DateTime? now,
    int newsDays = 30,
  }) {
    final t = now ?? DateTime.now();
    final t0 = DateTime(t.year, t.month, t.day);
    final out = <AgendaItem>[];
    for (final d in detachments) {
      if (!symbols.contains(d.symbol)) continue;
      final j = d.exDate?.difference(t0).inDays;
      out.add(
        AgendaItem(
          d.symbol,
          d.exDate,
          'Détachement ${d.amount == null ? '' : '${_n(d.amount!)} FCFA '}${j == null
              ? '(date à préciser)'
              : j == 0
              ? "aujourd'hui"
              : 'dans $j j'}',
          '${d.payDate == null ? '' : 'Paiement ${_dmy(d.payDate!)} · '}'
              '${d.source == 'BRVM' ? 'avis BRVM' : '${d.source} (estimé)'}'
              '${j != null && j <= 3 ? ' · pour toucher le dividende, détenir le titre la veille' : ''}',
          official: d.source == 'BRVM',
          upcoming: true,
          url: d.noticeUrl,
        ),
      );
    }
    final since = t0.subtract(Duration(days: newsDays));
    final seen = <String>{};
    for (final n in news) {
      if (n.date != null && n.date!.isBefore(since)) continue;
      final sym = _match(n, symbols, names);
      if (sym == null || !seen.add('$sym|${n.title}')) continue;
      final off = n.source == 'Avis BRVM' || n.source.startsWith('Communiqué') || n.source.startsWith('BOC');
      out.add(AgendaItem(sym, n.date, n.title, n.source, official: off, url: n.url.isEmpty ? null : n.url));
    }
    // échéances d'abord (plus proche en premier), puis infos officielles, puis le reste (plus récent en premier)
    int rank(AgendaItem a) => a.upcoming
        ? 0
        : a.official
        ? 1
        : 2;
    out.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      if (a.upcoming) return (a.date ?? DateTime(2999)).compareTo(b.date ?? DateTime(2999));
      return (b.date ?? DateTime(1900)).compareTo(a.date ?? DateTime(1900));
    });
    return out;
  }

  static String? _match(NewsItem n, Set<String> symbols, Map<String, String> names) {
    final hay = _fold('${n.company} ${n.title}');
    for (final s in symbols) {
      if (RegExp('\\b${RegExp.escape(s)}\\b').hasMatch(hay)) return s;
      final name = names[s];
      final key = name == null ? null : _key(name);
      if (key != null && key.length >= 4 && hay.contains(key)) return s;
    }
    return null;
  }

  /// Premier mot distinctif du nom (« SONATEL SENEGAL » → SONATEL, « ORANGE COTE D'IVOIRE » → ORANGE).
  static String? _key(String name) {
    const generic = {'SOCIETE', 'BANQUE', 'COMPAGNIE', 'GROUPE', 'BANK', 'SA', 'STE', 'LA', 'LE', 'LES', 'DE', 'DU', 'DES'};
    for (final w in _fold(name).split(RegExp(r'[^A-Z0-9]+'))) {
      if (w.length >= 4 && !generic.contains(w)) return w;
    }
    return null;
  }

  /// Majuscules sans accents : « Générale » et « GENERALE » se rejoignent.
  static String _fold(String s) {
    const from = 'ÀÂÄÁÃÇÈÉÊËÎÏÍÌÔÖÓÒÕÙÛÜÚŸ';
    const to = 'AAAAACEEEEIIIIOOOOOUUUUY';
    final u = s.toUpperCase();
    final b = StringBuffer();
    for (final ch in u.split('')) {
      final i = from.indexOf(ch);
      b.write(i < 0 ? ch : to[i]);
    }
    return b.toString();
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2).replaceAll('.', ',');
  static String _dmy(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}
