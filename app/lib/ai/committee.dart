import '../analysis/indicators.dart';
import '../data/models.dart';
import '../portfolio/portfolio.dart';
import 'llm.dart';

/// « Comité d'investissement » inspiré du board de founder-skill : plusieurs
/// membres, chacun avec UN cadre d'analyse, notent le titre, nomment ce qui
/// tuerait la thèse et votent. Un président synthétise un verdict.
/// Chaque membre peut tourner sur un fournisseur différent (Claude, GPT,
/// Gemini, Grok…) : on obtient un vrai avis multi-modèles.
class Persona {
  final String id, name, emoji, lens;
  const Persona(this.id, this.name, this.emoji, this.lens);
}

const personas = [
  Persona(
    'value',
    'Analyste Value',
    '🏛️',
    "Cadre Graham/Buffett : marge de sécurité, qualité du métier, avantage concurrentiel durable, "
        "valorisation (PER, rendement, prix vs plus bas/plus haut 52 semaines). Tu te méfies du momentum.",
  ),
  Persona(
    'dividend',
    'Chasseur de Dividendes',
    '💰',
    "Investisseur de rendement BRVM : régularité et soutenabilité du dividende, rendement net après IRVM, "
        "calendrier de détachement, risque de coupe. La BRVM est un marché de rendement.",
  ),
  Persona(
    'tech',
    'Analyste Technique',
    '📈',
    "Tendance (MM20/50/200), momentum, RSI, volumes et liquidité. Tu donnes des niveaux d'entrée, "
        "de stop et d'objectif chiffrés. Rappelle que la liquidité BRVM est faible (limites de variation ±7,5 %).",
  ),
  Persona(
    'risk',
    'Risk Manager',
    '🛡️',
    "Tu cherches ce qui peut mal tourner : risque pays/souverain UEMOA, concentration du portefeuille, "
        "liquidité (capacité à sortir), volatilité, drawdown, gouvernance, risque sectoriel. Tu proposes une taille de position max.",
  ),
];

const _guard =
    "Tu es membre d'un comité d'aide à la décision pour un investisseur particulier sur la BRVM "
    "(Bourse Régionale des Valeurs Mobilières, UEMOA, cotations en FCFA). Réponds en français, "
    "de façon concise et chiffrée. Utilise UNIQUEMENT les données fournies ; si une donnée manque "
    "(PER, résultats…), dis-le et indique où la vérifier (BOC, rapports annuels sur brvm.org). "
    "N'invente aucun chiffre. Ce n'est pas un conseil en investissement réglementé.";

String buildStockContext({
  required Quote? quote,
  required String symbol,
  required Indicators ind,
  required List<Candle> candles,
  required List<Dividend> dividends,
  required MarketSnapshot? market,
  required PortfolioSummary pf,
}) {
  final b = StringBuffer();
  b.writeln('### Titre $symbol ${quote != null ? '— ${quote.name} (${quote.sector}, ${quote.country})' : ''}');
  if (quote != null) {
    b.writeln(
      'Séance: cours ${quote.close.toStringAsFixed(0)} FCFA, variation ${quote.changePct.toStringAsFixed(2)} %, '
      'volume ${quote.volume.toStringAsFixed(0)}, veille ${quote.previous.toStringAsFixed(0)}',
    );
  }
  b.writeln(ind.toPrompt());
  if (candles.isNotEmpty) {
    // série hebdomadaire compacte pour donner la forme du graphe sans exploser le contexte
    final weekly = <String>[];
    for (var i = candles.length - 1; i >= 0 && weekly.length < 30; i -= 5) {
      final c = candles[i];
      weekly.add('${c.date.toIso8601String().substring(0, 10)}:${c.close.toStringAsFixed(0)}');
    }
    b.writeln('Clôtures hebdo (récent→ancien): ${weekly.join(', ')}');
  }
  final dv = dividends.where((d) => d.symbol == symbol).toList();
  if (dv.isNotEmpty) {
    b.writeln(
      'Dividendes: ${dv.map((d) => '${d.exDate?.toIso8601String().substring(0, 10)} net ${d.netAmount} FCFA (rdt ${d.yieldPct} %, ${d.status})').join(' | ')}',
    );
  } else {
    b.writeln('Dividendes: aucun dans le calendrier récent chargé.');
  }
  if (market != null) {
    b.writeln(marketContext(market, short: true));
    if (quote != null && quote.sector.isNotEmpty) {
      final peers = market.quotes.where((q) => q.sector == quote.sector && q.symbol != symbol);
      b.writeln(
        'Pairs du secteur: ${peers.map((q) => '${q.symbol} ${q.close.toStringAsFixed(0)} (${q.changePct.toStringAsFixed(1)}%)').join(', ')}',
      );
    }
  }
  final pos = pf.positions[symbol];
  b.writeln(
    pos != null && pos.qty > 0
        ? 'Position actuelle: ${pos.qty.toStringAsFixed(0)} titres, PRU ${pos.pru.toStringAsFixed(0)} FCFA'
        : 'Position actuelle: aucune.',
  );
  b.writeln('Trésorerie disponible: ${pf.cash.toStringAsFixed(0)} FCFA');
  return b.toString();
}

String marketContext(MarketSnapshot m, {bool short = false}) {
  final b = StringBuffer();
  b.writeln('### Marché BRVM — ${m.session} ${m.closed ? '(séance fermée)' : '(séance ouverte)'}');
  b.writeln(m.indices.map((i) => '${i.name} ${i.value.toStringAsFixed(2)} (${i.changePct?.toStringAsFixed(2)} %)').join(' | '));
  if (m.equityCap != null) b.writeln('Capitalisation actions ${(m.equityCap! / 1e9).toStringAsFixed(0)} Md FCFA');
  if (!short) {
    b.writeln('Symbole|Nom|Secteur|Cours|Var%|Volume');
    for (final q in m.quotes) {
      b.writeln(
        '${q.symbol}|${q.name}|${q.sector}|${q.close.toStringAsFixed(0)}|${q.changePct.toStringAsFixed(2)}|${q.volume.toStringAsFixed(0)}',
      );
    }
  }
  return b.toString();
}

String portfolioContext(PortfolioSummary pf, Map<String, double> prices) {
  final b = StringBuffer('### Mon portefeuille\n');
  for (final p in pf.positions.values.where((p) => p.qty > 0)) {
    final px = prices[p.symbol] ?? p.pru;
    b.writeln(
      '${p.symbol}: ${p.qty.toStringAsFixed(0)} titres, PRU ${p.pru.toStringAsFixed(0)}, cours ${px.toStringAsFixed(0)}, '
      'P/L latente ${((px - p.pru) * p.qty).toStringAsFixed(0)} FCFA, dividendes reçus ${p.dividends.toStringAsFixed(0)}',
    );
  }
  b.writeln(
    'Trésorerie ${pf.cash.toStringAsFixed(0)} | Apports nets ${pf.netDeposits.toStringAsFixed(0)} | '
    'Gain total ${pf.totalGain(prices).toStringAsFixed(0)} FCFA',
  );
  return b.toString();
}

class MemberOpinion {
  final Persona persona;
  final Provider provider;
  final String text;
  final bool error;
  MemberOpinion(this.persona, this.provider, this.text, {this.error = false});
}

class CommitteeResult {
  final List<MemberOpinion> members;
  final String verdict;
  final Provider chairProvider;
  CommitteeResult(this.members, this.verdict, this.chairProvider);
}

class Committee {
  /// [providers] : fournisseurs attribués en tourniquet aux membres.
  static Future<CommitteeResult> run(
    String context,
    List<Provider> providers, {
    String question = 'Faut-il acheter, renforcer, conserver, alléger ou éviter ce titre ?',
    void Function(MemberOpinion)? onMember,
  }) async {
    if (providers.isEmpty) throw Exception('Aucun fournisseur IA configuré (Réglages).');
    final futures = <Future<MemberOpinion>>[];
    // Un modèle local (Ollama) traite mieux les requêtes une par une.
    final sequential = providers.length == 1 && (providers.first == Provider.custom || providers.first == Provider.local);
    for (var i = 0; i < personas.length; i++) {
      final p = personas[i];
      final prov = providers[i % providers.length];
      if (sequential && futures.isNotEmpty) await futures.last;
      futures.add(() async {
        try {
          final t = await LlmClient.chat(prov, '$_guard\n\nTon rôle: ${p.name}. ${p.lens}', [
            ChatMsg(
              'user',
              '$context\n\nQuestion: $question\n\nFormat:\n**Note /10**\n**Thèse** (3 puces)\n**Ce qui tuerait la thèse** (2 puces)\n**Vote**: ACHETER / RENFORCER / CONSERVER / ALLÉGER / ÉVITER — avec condition éventuelle',
            ),
          ], maxTokens: 900);
          final o = MemberOpinion(p, prov, t);
          onMember?.call(o);
          return o;
        } catch (e) {
          final o = MemberOpinion(p, prov, '$e', error: true);
          onMember?.call(o);
          return o;
        }
      }());
    }
    final members = await Future.wait(futures);
    final chair = providers.first;
    final ok = members.where((m) => !m.error).toList();
    if (ok.isEmpty) {
      return CommitteeResult(members, 'Aucun membre n\'a pu répondre (voir erreurs).', chair);
    }
    final verdict = await LlmClient.chat(
      chair,
      '$_guard\n\nTu es le Président du comité. Tu confrontes les avis, tranches les désaccords avec les chiffres, et rends un verdict actionnable.',
      [
        ChatMsg(
          'user',
          '$context\n\n## Avis des membres\n${ok.map((m) => '### ${m.persona.name} (${providerLabels[m.provider]})\n${m.text}').join('\n\n')}\n\n'
              'Rends:\n1. **Verdict** (un mot parmi ACHETER/RENFORCER/CONSERVER/ALLÉGER/ÉVITER) + score de conviction /10\n'
              '2. Décompte des votes\n3. **Plan d\'action** : prix d\'entrée, taille max (% du portefeuille), stop, objectif, horizon\n'
              '4. **Conditions** à vérifier avant d\'agir (checklist)\n5. Points de désaccord entre membres',
        ),
      ],
      maxTokens: 1400,
    );
    return CommitteeResult(members, verdict, chair);
  }
}
