import 'package:flutter/material.dart';

import '../analysis/order_book.dart';
import 'experience.dart';
import 'fmt.dart';

/// Aucun fournisseur de carnet n'est branché. L'exemple est volontairement isolé.
class OrderBookScreen extends StatefulWidget {
  final String symbol;
  const OrderBookScreen({super.key, required this.symbol});
  @override
  State<OrderBookScreen> createState() => _OrderBookScreenState();
}

class _OrderBookScreenState extends State<OrderBookScreen> {
  bool demo = false;
  OrderSide side = OrderSide.buy;
  final quantity = TextEditingController(text: '7');
  final limit = TextEditingController(text: '110');
  final fee = TextEditingController(text: '1');
  BookEstimate? result;
  String? error;
  late final snapshot = BookSnapshot(
    symbol: 'EXEMPLE',
    source: 'Scénario pédagogique synthétique, sans lien avec un titre coté',
    observedAt: DateTime.now().toUtc(),
    demonstration: true,
    bids: const [BookLevel(90, 4), BookLevel(85, 6), BookLevel(80, 10)],
    asks: const [BookLevel(100, 5), BookLevel(110, 3), BookLevel(120, 10)],
  );
  @override
  void dispose() {
    quantity.dispose();
    limit.dispose();
    fee.dispose();
    super.dispose();
  }

  void calculate() {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      double parse(String v) => double.parse(v.replaceAll(' ', '').replaceAll(',', '.'));
      final r = estimateBook(
        snapshot: snapshot,
        side: side,
        quantity: int.parse(quantity.text.trim()),
        limit: parse(limit.text),
        feePercent: parse(fee.text),
        now: DateTime.now(),
      );
      setState(() {
        result = r;
        error = null;
      });
    } catch (_) {
      setState(() {
        result = null;
        error = 'Vérifiez la quantité entière positive, le prix et les frais (0 à moins de 100 %).';
      });
    }
  }

  Widget explain(String title, String text) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: Text(title),
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Align(alignment: Alignment.centerLeft, child: Text(text)),
      ),
    ],
  );
  Widget input(TextEditingController controller, String label, String unit, String key, {bool integer = false}) => TextField(
    key: ValueKey(key),
    controller: controller,
    onChanged: (_) => setState(() {
      result = null;
      error = null;
    }),
    keyboardType: TextInputType.numberWithOptions(decimal: !integer),
    decoration: InputDecoration(labelText: label, suffixText: unit),
  );
  Widget levelRow(String left, String center, String right, {bool header = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(left, style: TextStyle(fontWeight: header ? FontWeight.w600 : null)),
        ),
        Expanded(child: Text(center, textAlign: TextAlign.center)),
        Expanded(child: Text(right, textAlign: TextAlign.right)),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(demo ? 'Exemple pédagogique' : 'Achats et ventes · ${widget.symbol}'),
        actions: const [ExperienceModeButton()],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (demo)
              Material(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.science_outlined),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('Démonstration fictive\nAucune donnée de ${'ce titre'}', style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      IconButton(
                        tooltip: 'Quitter la démonstration',
                        onPressed: () => setState(() {
                          demo = false;
                          result = null;
                        }),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (!demo) ...[
                    const Icon(Icons.receipt_long_outlined, size: 36),
                    const SizedBox(height: 16),
                    Text('Carnet indisponible', style: t.headlineSmall),
                    const SizedBox(height: 8),
                    const Text(
                      'Aucune source de profondeur de marché vérifiée n’est raccordée pour ce titre. Le dernier cours et le volume échangé ne permettent pas de reconstituer les ordres en attente.',
                    ),
                    const SizedBox(height: 20),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => demo = true),
                      icon: const Icon(Icons.school_outlined),
                      label: const Text('Ouvrir la démonstration'),
                    ),
                    const SizedBox(height: 20),
                    Text('Comprendre avant de décider', style: t.titleMedium),
                  ] else ...[
                    Text('Un carnet, deux intentions', style: t.titleLarge),
                    const SizedBox(height: 8),
                    const Text(
                      'Prix et quantités inventés pour apprendre. Ces propositions ne décrivent aucune entreprise et ne sont jamais transmises au portefeuille.',
                    ),
                    const SizedBox(height: 16),
                    Text('Acheteurs — du prix le plus élevé au plus bas', style: t.titleSmall),
                    levelRow('Prix FCFA', 'Quantité', 'Cumul', header: true),
                    for (var i = 0; i < snapshot.bids.length; i++)
                      levelRow(
                        n0(snapshot.bids[i].price),
                        '${snapshot.bids[i].quantity}',
                        '${snapshot.bids.take(i + 1).fold<int>(0, (s, l) => s + l.quantity)}',
                      ),
                    const Divider(),
                    const SizedBox(height: 12),
                    Text('Vendeurs — du prix le plus bas au plus élevé', style: t.titleSmall),
                    levelRow('Prix FCFA', 'Quantité', 'Cumul', header: true),
                    for (var i = 0; i < snapshot.asks.length; i++)
                      levelRow(
                        n0(snapshot.asks[i].price),
                        '${snapshot.asks[i].quantity}',
                        '${snapshot.asks.take(i + 1).fold<int>(0, (s, l) => s + l.quantity)}',
                      ),
                    const Divider(),
                    const SizedBox(height: 20),
                    Text('Comprendre mon ordre à cours limité', style: t.titleLarge),
                    const SizedBox(height: 12),
                    SegmentedButton<OrderSide>(
                      segments: const [
                        ButtonSegment(value: OrderSide.buy, label: Text('Acheter')),
                        ButtonSegment(value: OrderSide.sell, label: Text('Vendre')),
                      ],
                      selected: {side},
                      onSelectionChanged: (s) => setState(() {
                        side = s.first;
                        result = null;
                      }),
                    ),
                    const SizedBox(height: 16),
                    input(quantity, 'Quantité', 'titres', 'book-quantity', integer: true),
                    const SizedBox(height: 16),
                    input(limit, side == OrderSide.buy ? 'Prix maximal d’achat' : 'Prix minimal de vente', 'FCFA', 'book-limit'),
                    const SizedBox(height: 16),
                    input(fee, 'Frais proportionnels hypothétiques', '%', 'book-fee'),
                    const SizedBox(height: 8),
                    const Text(
                      'Hypothèse pédagogique : sans minimum de commission, taxes ni autres frais. Ce n’est pas un tarif SGI.',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                    FilledButton(onPressed: calculate, child: const Text('Expliquer le résultat')),
                    if (result case final r?) ...[
                      const SizedBox(height: 24),
                      Text(
                        r.covered == 0
                            ? 'Aucune quantité compatible'
                            : r.remaining > 0
                            ? 'Couverture partielle'
                            : 'Couverture complète sur cet exemple',
                        style: t.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text('${r.covered} titres compatibles sur ${r.requested} demandés. ${r.remaining} non couverts.'),
                      const SizedBox(height: 8),
                      if (r.covered > 0) ...[
                        Text('Prix moyen théorique ≈ ${n2(r.averagePrice)} FCFA'),
                        Text('Nominal couvert : ${fcfa(r.nominal)}'),
                        Text('Frais hypothétiques : ${n2(r.fees)} FCFA'),
                        Text('${side == OrderSide.buy ? 'Débit' : 'Crédit'} théorique : ${n2(r.cash)} FCFA', style: t.titleSmall),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        r.covered == 0 ? 'Votre limite ne rencontre aucune proposition opposée dans cet exemple.' : 'Les niveaux compatibles sont parcourus du meilleur prix au moins favorable, sans dépasser votre limite ni les quantités affichées.',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Couverture ne signifie pas exécution. Aucune priorité, concurrence ou évolution du carnet n’est simulée. Cet exemple ne calcule pas le cours d’un fixing BRVM. Aucun ordre n’est transmis.',
                      ),
                    ],
                    const SizedBox(height: 24),
                  ],
                  explain(
                    'Dernier cours ou prix disponible ?',
                    'Le dernier cours est celui d’un échange passé. Le meilleur acheteur propose un prix pour acheter ; le meilleur vendeur demande un prix pour vendre. Aucun de ces prix ne garantit votre prochain échange.',
                  ),
                  explain(
                    'Pourquoi un écart entre achat et vente ?',
                    'L’écart, ou spread, sépare le meilleur prix acheteur du meilleur prix vendeur. Un écart large peut rendre une entrée puis une sortie plus coûteuses, en plus des frais.',
                  ),
                  explain(
                    'Volume ou liquidité ?',
                    'Le volume mesure des échanges déjà réalisés. La liquidité dépend aussi des propositions disponibles et de leur évolution. Un gros volume passé ne garantit pas que votre quantité est disponible maintenant.',
                  ),
                  explain(
                    'Que change le fixing ?',
                    'Dans une phase de fixing, des ordres sont confrontés selon les règles de marché pour déterminer un cours. Il ne faut pas appliquer automatiquement le raisonnement d’un marché continu. Vérifiez la phase de cotation et les conditions auprès de votre SGI.',
                  ),
                  explain(
                    'L’entreprise vaut-elle ce prix ?',
                    'Le carnet décrit des intentions, pas la valeur fondamentale. Consultez séparément résultats, dividendes, endettement et risques. Ni la couleur des bougies ni un déséquilibre du carnet ne constituent une recommandation certaine.',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
