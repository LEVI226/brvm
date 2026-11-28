// Jeux de données « pire cas » pour stress-tester l'interface (break-ui).
// DEV UNIQUEMENT : actif seulement si l'app est compilée avec
//   --dart-define=BRVM_DEV=true
// Une barre « Démo / Pire cas / Vide / Un » apparaît alors en bas de l'écran.
import 'package:flutter/material.dart';

import '../data/models.dart';
import '../state.dart';

const kDevFixtures = bool.fromEnvironment('BRVM_DEV');

enum Fixture { live, worst, empty, one }

MarketSnapshot _snap(List<Quote> q, {List<IndexValue>? idx, String? session}) => MarketSnapshot(
      session: session ?? 'Vendredi, 27 novembre, 2026 - 15:30',
      closed: true,
      quotes: q,
      indices: idx ??
          [IndexValue('BRVM-C', 453.34, -0.05), IndexValue('BRVM-30', 219.46, 0.06), IndexValue('BRVM-PRES', 172.02, -0.81)],
      tradedValue: 1332991572,
      equityCap: 17777922130900,
      bondCap: 13422109672311,
      fetchedAt: DateTime.now(),
    );

/// Valeurs réalistes : le plus long nom réel de la cote, une future
/// introduction (SIR, annoncée dans la presse), un titre à 1 chiffre (ETIT
/// a coté 50), un cours à 6 chiffres, des champs manquants, les limites ±7,5 %.
List<Quote> worstQuotes() => [
      Quote(
          symbol: 'BICB',
          name: 'BANQUE INTERNATIONALE POUR L’INDUSTRIE ET LE COMMERCE DU BENIN',
          volume: 1234567,
          previous: 6600,
          open: 6600,
          close: 7095,
          changePct: 7.5,
          sector: 'Services Financiers'),
      Quote(
          symbol: 'CBIBF',
          name: 'CORIS BANK INTERNATIONAL BURKINA FASO',
          volume: 0,
          previous: 24000,
          open: 0,
          close: 24000,
          changePct: 0,
          sector: ''),
      Quote(
          symbol: 'SIRC',
          name: 'SOCIÉTÉ IVOIRIENNE DE RAFFINAGE — NOUVELLE INTRODUCTION EN BOURSE (OPV 2026)',
          volume: 98765432,
          previous: 125000,
          open: 125000,
          close: 116250,
          changePct: -7.0,
          sector: 'Consommation Discrétionnaire'),
      Quote(symbol: 'ETIT', name: 'ECOBANK TRANS. INCORP. TG', volume: 1, previous: 8, open: 8, close: 7, changePct: -12.5, sector: 'Services Financiers'),
      Quote(symbol: 'UNLC', name: 'UNILEVER COTE D\'IVOIRE', volume: 3, previous: 38850, open: 38850, close: 38850, changePct: 0, sector: 'Consommation de Base'),
      Quote(symbol: 'S', name: 'X', volume: 12, previous: 1, open: 1, close: 1, changePct: 0.01, sector: 'Télécommunications'),
      for (var i = 0; i < 40; i++)
        Quote(symbol: 'T${i.toString().padLeft(3, '0')}C', name: 'TITRE DE TEST NUMÉRO $i', volume: i * 37.0, previous: 1000.0 + i, open: 1000, close: 1000.0 + i * 3, changePct: (i - 20) / 3, sector: 'Industriels'),
    ];

void applyFixture(Fixture f) {
  final st = MarketStore.instance;
  switch (f) {
    case Fixture.live:
      st.refresh();
      return;
    case Fixture.worst:
      st.debugSet(
        _snap(worstQuotes(),
            idx: [IndexValue('BRVM-C', 12345.67, null), IndexValue('BRVM-30', 0, -100)],
            session: 'Vendredi, 27 novembre, 2026 - 15:30 (séance prolongée suite à un incident technique sur la plateforme de négociation)'),
        error: 'Réseau : Exception: Réseau : ClientException with SocketException: Failed host lookup: \'www.brvm.org\' '
            '(OS Error: No address associated with hostname, errno = 7), uri=https://www.brvm.org/fr/cours-actions/0',
      );
    case Fixture.empty:
      st.debugSet(_snap([], idx: []));
    case Fixture.one:
      st.debugSet(_snap([worstQuotes()[4]]));
  }
}

/// Barre dev en bas d'écran : neutre, sans animation sur le contenu.
class DevFixtureBar extends StatefulWidget {
  const DevFixtureBar({super.key});
  @override
  State<DevFixtureBar> createState() => _DevFixtureBarState();
}

class _DevFixtureBarState extends State<DevFixtureBar> {
  Fixture f = Fixture.live;
  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFFE5E7EB),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (v, l) in [(Fixture.live, 'Démo'), (Fixture.worst, 'Pire cas'), (Fixture.empty, 'Vide'), (Fixture.one, 'Un')])
              GestureDetector(
                onTap: () {
                  setState(() => f = v);
                  applyFixture(v);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: f == v ? Colors.white : null, borderRadius: BorderRadius.circular(16)),
                  child: Text(l, style: const TextStyle(fontSize: 12, color: Colors.black87)),
                ),
              ),
          ]),
        ),
      );
}
