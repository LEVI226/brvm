import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai/llm.dart';
import 'ai/on_device.dart';
import 'alerts/background.dart';
import 'alerts/channels.dart';
import 'analysis/discipline.dart';
import 'core/error_log.dart';
import 'dev/fixtures.dart';
import 'portfolio/portfolio.dart';
import 'state.dart';
import 'ui/alerts_screen.dart';
import 'ui/market_screen.dart';
import 'ui/news_screen.dart';
import 'ui/portfolio_screen.dart';
import 'ui/stock_screen.dart';
import 'ui/theme.dart';
import 'ui/tools_screen.dart';
import 'ui/watch_screen.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ErrorLog.instance.install();
  await initializeDateFormatting('fr_FR');
  await OnDeviceAi.instance.load();
  await LlmConfig.instance.load();
  await PortfolioStore.instance.load();
  await PortfolioStore.virtual.load();
  await JournalStore.instance.load();
  MarketStore.instance.init(); // non bloquant : affiche le cache puis rafraîchit
  // Autorisation des notifications : demandée une fois, quand la 1re alerte est créée
  PortfolioStore.onFirstAlert = () async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('notif_asked') ?? false) return;
    await p.setBool('notif_asked', true);
    await Channels.requestLocalPermission();
  };
  runApp(const BrvmApp());
  // alertes : canal de notification + tâche de fond (non bloquant)
  AlertConfig.load()
      .then((c) async {
        await Channels.initLocal();
        await AlertScheduler.apply(c.backgroundMinutes);
        // L'autorisation des notifications est demandée à la création de la 1re alerte.
      })
      .catchError((_) {});
}

class BrvmApp extends StatelessWidget {
  const BrvmApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'BRVM Décision',
    debugShowCheckedModeBanner: false,
    theme: Brand.theme(Brightness.light),
    darkTheme: Brand.theme(Brightness.dark),
    locale: const Locale('fr'),
    supportedLocales: const [Locale('fr'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    // Respecte la taille de police système, plafonnée pour garder les tableaux lisibles.
    builder: (context, child) => MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: kDevFixtures
          ? Stack(
              children: [
                child!,
                const Positioned(left: 0, right: 0, bottom: 84, child: Center(child: DevFixtureBar())),
              ],
            )
          : child!,
    ),
    home: const Home(),
  );
}

class _Dest {
  final IconData icon, selected;
  final String label, title;
  const _Dest(this.icon, this.selected, this.label, this.title);
}

const _dests = [
  _Dest(Icons.candlestick_chart_outlined, Icons.candlestick_chart, 'Marché', 'Marché BRVM'),
  _Dest(Icons.star_outline_rounded, Icons.star_rounded, 'Suivi', 'Suivi'),
  _Dest(Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Portefeuille', 'Mon portefeuille'),
  _Dest(Icons.newspaper_outlined, Icons.newspaper, 'Actus', 'Actualités & opérations'),
  _Dest(Icons.handyman_outlined, Icons.handyman, 'Outils', 'Outils & simulateurs'),
];

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  String? selected; // titre ouvert dans le panneau de droite (tablette)

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        // Classes de fenêtre Material 3 : compact < 600 ≤ moyen < 840 ≤ étendu
        final medium = c.maxWidth >= 600;
        final wide = c.maxWidth >= 840;
        final extended = c.maxWidth >= 1200;
        final market = MarketScreen(onSelect: wide ? (s) => setState(() => selected = s) : null, selected: wide ? selected : null);
        final pages = <Widget>[
          wide
              ? Row(
                  children: [
                    SizedBox(width: extended ? 460 : 400, child: market),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: selected == null
                            ? const EmptyState(
                                icon: Icons.touch_app_outlined,
                                title: 'Choisis un titre',
                                subtitle: 'Sa fiche complète s\'affiche ici.',
                              )
                            : StockScreen(key: ValueKey(selected), symbol: selected!),
                      ),
                    ),
                  ],
                )
              : market,
          const WatchScreen(),
          const PortfolioScreen(),
          const NewsScreen(),
          const ToolsScreen(),
        ];
        final stack = IndexedStack(index: tab, children: pages);
        // Moyen (600-839) : un seul panneau, mais largeur de lecture bornée pour que
        // le nom du titre et son cours ne soient pas séparés par tout l'écran.
        final body = medium && !wide
            ? Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: stack),
              )
            : stack;
        final appBar = AppBar(
          title: Row(
            children: [
              Image.asset('assets/icon/icon.png', width: 28, height: 28, semanticLabel: ''),
              const SizedBox(width: 10),
              Flexible(child: Text(_dests[tab].title, overflow: TextOverflow.ellipsis)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Alertes & notifications',
              icon: const Icon(Icons.notifications_none),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsScreen())),
            ),
            if (tab == 0)
              ListenableBuilder(
                listenable: MarketStore.instance,
                builder: (c, _) => IconButton(
                  tooltip: 'Rafraîchir les cours',
                  icon: const Icon(Icons.refresh),
                  onPressed: MarketStore.instance.loading ? null : MarketStore.instance.refresh,
                ),
              ),
          ],
        );
        final narrowNav = MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 380;
        if (!medium) {
          return Scaffold(
            appBar: appBar,
            body: body,
            bottomNavigationBar: NavigationBar(
              // Écran étroit ou grande police : seul l'onglet actif affiche son libellé
              // (sinon « Portefeuille » passe sur deux lignes).
              labelBehavior: narrowNav
                  ? NavigationDestinationLabelBehavior.onlyShowSelected
                  : NavigationDestinationLabelBehavior.alwaysShow,
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: [
                for (final d in _dests)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selected),
                    // ~64 dp par onglet : « Portefeuille » se coupait en deux lignes en grande police
                    label: narrowNav && d.label == 'Portefeuille' ? 'Avoirs' : d.label,
                    tooltip: d.label,
                  ),
              ],
            ),
          );
        }
        return Scaffold(
          appBar: appBar,
          body: Row(
            children: [
              NavigationRail(
                extended: extended,
                selectedIndex: tab,
                labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                onDestinationSelected: (i) => setState(() => tab = i),
                destinations: [
                  for (final d in _dests)
                    NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: body),
            ],
          ),
        );
      },
    );
  }
}
