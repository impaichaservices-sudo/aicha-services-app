/// Commandes directes (boutique, téléphone, WhatsApp, rendez-vous…).
/// Elles sont enregistrées dans la collection `orders` avec `source` ≠ 'app'.

/// Origine de la commande.
const directSources = {
  'boutique': 'Visite en boutique',
  'telephone': 'Appel téléphonique',
  'whatsapp': 'WhatsApp',
  'rdv': 'Rendez-vous',
  'autre': 'Autre demande',
};

/// Champs possibles d'une prestation.
const specLabels = {
  'dimensions': 'Dimensions',
  'support': 'Matière / support',
  'couleurs': 'Couleurs',
  'finitions': 'Finitions',
  'tailles': 'Tailles',
  'emplacement': 'Emplacement du marquage',
  'format': 'Format',
  'papier': 'Papier',
  'texte': 'Texte à imprimer',
};

class DirectCategory {
  final String label;
  final bool proof; // validation de maquette obligatoire
  final List<String> fields;
  const DirectCategory(this.label, this.proof, this.fields);
}

/// Catégories de prestation et champs adaptés.
const directCategories = {
  'grand_format': DirectCategory('Grand format', true, ['dimensions', 'support', 'finitions', 'couleurs']),
  'serigraphie': DirectCategory('Sérigraphie', true, ['support', 'couleurs', 'emplacement', 'tailles']),
  'tshirts': DirectCategory('Tee-shirts personnalisés', true, ['tailles', 'couleurs', 'emplacement', 'support']),
  'sublimation': DirectCategory('Sublimation', true, ['support', 'dimensions', 'couleurs']),
  'flocage': DirectCategory('Flocage', true, ['support', 'tailles', 'couleurs', 'emplacement']),
  'cartes': DirectCategory('Cartes et invitations', true, ['format', 'papier', 'finitions', 'texte']),
  'numerique': DirectCategory('Impression numérique', true, ['format', 'papier', 'couleurs', 'finitions']),
  'objets': DirectCategory('Objets publicitaires', true, ['support', 'couleurs', 'emplacement']),
  'infographie': DirectCategory('Infographie', true, ['format', 'texte']),
  'autre': DirectCategory('Autres prestations', false, ['dimensions', 'support', 'finitions']),
};

String categoryLabel(String k) => directCategories[k]?.label ?? 'Prestation';

/// Moyens de paiement (mêmes valeurs que la caisse).
/// Mêmes codes que la caisse (pour que les rapports comptent juste).
const directPayMethods = {
  'especes': 'Espèces',
  'orange': 'Orange Money',
  'moov': 'Moov Money',
  'wave': 'Wave',
  'autre': 'Virement / autre',
};

/// Étapes d'une commande directe (adaptées : sans maquette, on saute la conception).
const directStepsWithProof = [
  'recue',
  'rdv',
  'confirmee',
  'affectee',
  'conception',
  'maquette_envoyee',
  'attente_validation',
  'maquette_validee',
  'production',
  'controle',
  'prete',
  'livree',
];

const directStepsNoProof = [
  'recue',
  'rdv',
  'confirmee',
  'affectee',
  'production',
  'controle',
  'prete',
  'livree',
];

/// Libellés des nouvelles étapes (ajoutés à ceux des commandes de l'application).
const directStatusLabels = {
  'recue': 'Commande reçue',
  'rdv': 'Rendez-vous planifié',
  'affectee': 'Agent affecté',
  'conception': 'En conception',
  'maquette_envoyee': 'Maquette envoyée',
  'attente_validation': 'En attente de validation',
  'modif': 'Modification demandée',
  'maquette_validee': 'Maquette validée',
  'production': 'En production',
  'controle': 'Contrôle qualité',
};

/// Message au client à chaque étape (WhatsApp ou notification).
const directStatusMessages = {
  'recue': 'Nous avons bien reçu votre commande.',
  'rdv': 'Votre rendez-vous est planifié.',
  'confirmee': 'Votre commande est confirmée.',
  'affectee': 'Un agent s\'occupe de votre commande.',
  'conception': 'Votre maquette est en cours de conception.',
  'maquette_envoyee': 'Votre maquette est prête : merci de la vérifier et de la valider.',
  'attente_validation': 'Nous attendons votre validation de la maquette.',
  'maquette_validee': 'Merci, votre maquette est validée.',
  'production': 'Votre commande est en production.',
  'controle': 'Votre commande est en contrôle qualité.',
  'prete': 'Votre commande est prête ✅ Vous pouvez passer la récupérer.',
  'livree': 'Votre commande a été livrée. Merci de votre confiance !',
};
