import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Identité AÏCHA SERVICES : nom, slogan, couleurs, logo.
class AppConfig {
  static const shopName = 'AÏCHA SERVICES';
  static const fullName = 'AÏCHA SERVICES MARKET';
  static const shortName = 'Aïcha Services';
  static const slogan = 'Votre satisfaction est notre engagement';
  /// Nom de version affiché aux utilisateurs (fixe pendant la phase de test).
  /// Le numéro interne de compilation, lui, augmente à chaque mise à jour
  /// (obligatoire pour Android) mais n'est plus affiché.
  static const versionName = '1.0 (bêta)';

  /// Version publiée sur le Play Store (compilée avec --dart-define=PLAY_STORE=true) :
  /// pas de mise à jour intégrée ni d'autorisations refusées par Google.
  static const playStore = bool.fromEnvironment('PLAY_STORE');

  /// Version navigateur (PC) : boutique pour les clients uniquement.
  static const isWeb = kIsWeb;

  /// Site de l'application (page de téléchargement + boutique en ligne).
  static const siteUrl = 'https://aichaservices.com/';
  static const androidApkUrl = 'https://aichaservices.com/aicha-services.apk';

  /// Pages publiques (GitHub Pages du dépôt).
  static const privacyUrl =
      'https://aichaservices.com/confidentialite.html';
  static const downloadPageUrl = 'https://aichaservices.com/telecharger.html';
  static const deleteAccountUrl =
      'https://aichaservices.com/suppression-compte.html';
  static const tagline = 'Impression • Personnalisation • Formation';
  static const logo = 'assets/logo.png';

  // Couleurs du logo (vert un peu foncé pour rester lisible sur blanc)
  static const green = Color(0xFF148A0E);
  static const deepGreen = Color(0xFF0E7A12);
  static const brightGreen = Color(0xFF3CC01E);
  static const softGreen = Color(0xFFE3F4DD);
  static const line = Color(0xFFECEFEC);
  static const muted = Color(0xFF5E655F);
  /// Police des titres (proche des lettres du logo).
  static const headFont = 'Montserrat';
  static const lightGreen = Color(0xFF36BE19);
  static const paleGreen = Color(0xFFEAF6E5);
  static const black = Color(0xFF111111);

  /// Boutique par défaut (le multi-boutiques arrive à l'étape 2).
  static const defaultShopId = 'main';

  /// Identifiants (UID) des comptes Super Admin. Ajouter un UID ici
  /// ET dans firestore.rules pour donner l'accès Gestion.
  static const adminUids = <String>{
    'JJj2RolSbmVlWc3n4qT6NvAhxZ63',
  };

  static const about =
      'AÏCHA SERVICES est une entreprise multi-prestations : impression, '
      'personnalisation (t-shirts, maillots, objets), formations et autres '
      'services. Commandez depuis l\'application, discutez avec notre équipe '
      'et suivez votre commande jusqu\'à la livraison ou au retrait.';
}

/// Catégories de services.
const itemTypes = {
  'impression': 'Impression',
  'personnalisation': 'Personnalisation',
  'formation': 'Formation',
  'autre': 'Autres services',
};

const itemTypeIcons = <String, IconData>{
  'impression': Icons.print_rounded,
  'personnalisation': Icons.checkroom_rounded,
  'formation': Icons.school_rounded,
  'autre': Icons.design_services_rounded,
};

/// Types d'offres affichées dans « Nos offres ».
const promoKinds = {
  'promotion': 'Promotion',
  'reduction': 'Réduction',
  'nouveau_service': 'Nouveau service',
  'nouvelle_formation': 'Nouvelle formation',
  'annonce': 'Annonce',
};
