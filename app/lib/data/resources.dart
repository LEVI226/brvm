// Ressources en ligne sur la BRVM. Les ajouts officiels ont été consultés le 10/12/2026.
class Resource {
  final String title, url, desc;
  const Resource(this.title, this.url, this.desc);
}

class ResourceGroup {
  final String title;
  final List<Resource> items;
  const ResourceGroup(this.title, this.items);
}

const resourceGroups = [
  ResourceGroup('Officiel BRVM', [
    Resource('BRVM — site officiel', 'https://www.brvm.org/fr', 'Cours, indices, avis, sociétés cotées'),
    Resource(
      'Bulletins officiels de la cote (BOC)',
      'https://www.brvm.org/fr/bulletins-officiels-de-la-cote',
      'Le PDF de chaque séance : cours, volumes, ratios',
    ),
    Resource('Comment investir à la BRVM', 'https://www.brvm.org/fr/comment-investir-la-brvm', 'Le guide officiel pour débuter'),
    Resource('Liste des SGI agréées', 'https://www.brvm.org/fr/intervenants/sgi/tous', 'Pour ouvrir un compte-titres dans ton pays'),
    Resource(
      'Convocations d’assemblées générales',
      'https://www.brvm.org/fr/emetteurs/type-annonces/convocations-assemblees-generales',
      'Dates d’AG et projets de dividendes',
    ),
    Resource('Application mobile BRVM', 'https://www.brvm.org/fr/application-mobile', 'L’appli officielle de la bourse'),
    Resource('BRVM Investment Days', 'https://brvminvestmentdays.com', 'Rencontres investisseurs / sociétés cotées'),
  ]),
  ResourceGroup('Régulateurs et institutions', [
    Resource('AMF-UMOA', 'https://www.amf-umoa.org', 'Le gendarme du marché : visas d’OPV, SGI agréées, alertes arnaques'),
    Resource('DC/BR', 'https://www.dcbr.org', 'Dépositaire central : règlement-livraison et paiement des dividendes'),
    Resource('BCEAO', 'https://www.bceao.int', 'Banque centrale : taux directeurs, inflation, statistiques'),
    Resource('UMOA-Titres', 'https://www.umoatitres.org', 'Calendrier des émissions de titres publics (bons, obligations)'),
  ]),
  ResourceGroup('Rapports et dividendes', [
    Resource(
      'Rapports financiers des sociétés cotées',
      'https://brvm.org/fr/rapports-societes-cotees',
      'Retrouver les états et rapports publiés par émetteur.',
    ),
    Resource(
      'Calendrier officiel des dividendes',
      'https://www.brvm.org/fr/esv/paiement-de-dividendes',
      'Vérifier le montant net, le détachement, le paiement et l’avis officiel.',
    ),
  ]),
  ResourceGroup('Marché et frais', [
    Resource(
      'Horaires de cotation',
      'https://www.brvm.org/fr/horaires-de-cotation',
      'Distinguer fixing, cotation en continu et horaires exceptionnels.',
    ),
    Resource(
      'Frais applicables en bourse',
      'https://brvm.org/fr/node/312',
      'Identifier les commissions, le courtage et les taxes.',
    ),
    Resource(
      'Annuaire des SGI au Burkina Faso',
      'https://brvm.org/fr/pays-sgi/burkina-faso',
      'Trouver les contacts locaux pour demander le barème à jour.',
    ),
    Resource(
      'Données de fin de journée',
      'https://www.brvm.org/fr/donnees-de-fin-de-journee',
      'Consulter l’offre officielle de données de séance.',
    ),
    Resource(
      'Flux différé de la BRVM',
      'https://www.brvm.org/fr/flux-differe',
      'Consulter l’offre de données différées de 15 minutes.',
    ),
    Resource(
      'Flux temps réel de la BRVM',
      'https://www.brvm.org/fr/flux-en-temps-reel',
      'Consulter l’offre officielle ; accès distinct du site public.',
    ),
  ]),
  ResourceGroup('Protection des investisseurs', [
    Resource(
      'Communiqués de l’AMF-UMOA',
      'https://www.amf-umoa.org/publication/communique',
      'Lire les avis et mises en garde du régulateur.',
    ),
  ]),
  ResourceGroup('Données et analyses', [
    Resource('Sika Finance', 'https://www.sikafinance.com', 'Cours, historiques, dividendes, actualités'),
    Resource('Richbourse', 'https://www.richbourse.com', 'Analyses de sociétés, dividendes, palmarès'),
    Resource('BRVM Tracker', 'https://brvmtracker.com', 'Suivi de la vraie rentabilité d’un portefeuille'),
    Resource('African Markets', 'https://www.african-markets.com/fr/', 'Bourses africaines, dont la BRVM'),
    Resource('Investing — BRVM Composite', 'https://fr.investing.com/indices/brvm-composite', 'Graphique et historique de l’indice'),
  ]),
  ResourceGroup('Presse économique', [
    Resource('Financial Afrik', 'https://www.financialafrik.com', 'Finance et marchés en Afrique de l’Ouest'),
    Resource('Ecofin Agency', 'https://www.ecofinagency.com', 'Actualité économique africaine'),
  ]),
];
