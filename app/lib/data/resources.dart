// Ressources en ligne sur la BRVM, liens vérifiés (réponse HTTP 200) le 28/11/2026.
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
