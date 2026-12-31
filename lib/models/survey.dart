import 'package:cloud_firestore/cloud_firestore.dart';

/// Type de question : étoiles (1 à 5), choix unique, réponse libre.
class SurveyQuestion {
  final String id;
  final String type; // 'stars' | 'choice' | 'text'
  final String label;
  final List<String> options;

  const SurveyQuestion({required this.id, required this.type, required this.label, this.options = const []});

  factory SurveyQuestion.fromMap(Map<String, dynamic> m) => SurveyQuestion(
        id: (m['id'] ?? '') as String,
        type: (m['type'] ?? 'text') as String,
        label: (m['label'] ?? '') as String,
        options: ((m['options'] as List?) ?? const []).map((e) => '$e').toList(),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type,
        'label': label,
        if (type == 'choice') 'options': options,
      };
}

class Survey {
  final String id;
  final String title;
  final String intro;
  final List<SurveyQuestion> questions;
  final bool active;
  final DateTime? createdAt;
  final String shopId;

  const Survey({
    required this.id,
    required this.title,
    required this.intro,
    required this.questions,
    required this.active,
    required this.createdAt,
    required this.shopId,
  });

  factory Survey.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    return Survey(
      id: doc.id,
      title: (d['title'] ?? '') as String,
      intro: (d['intro'] ?? '') as String,
      questions: ((d['questions'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => SurveyQuestion.fromMap(Map<String, dynamic>.from(m)))
          .toList(),
      active: d['active'] == true,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
      shopId: (d['shopId'] ?? 'main') as String,
    );
  }
}

class SurveyResponse {
  final String id;
  final Map<String, dynamic> answers;
  final DateTime? at;
  final String name;
  final String source;

  const SurveyResponse({required this.id, required this.answers, required this.at, required this.name, required this.source});

  factory SurveyResponse.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    return SurveyResponse(
      id: doc.id,
      answers: Map<String, dynamic>.from((d['answers'] as Map?) ?? const {}),
      at: (d['at'] as Timestamp?)?.toDate(),
      name: (d['name'] ?? '') as String,
      source: (d['source'] ?? '') as String,
    );
  }
}
