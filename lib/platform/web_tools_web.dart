// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';

String _mimeOf(String name) {
  final ext = name.split('.').last.toLowerCase();
  const m = {
    'pdf': 'application/pdf',
    'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png',
    'webp': 'image/webp', 'gif': 'image/gif',
    'm4a': 'audio/mp4', 'aac': 'audio/aac', 'mp3': 'audio/mpeg',
    'ogg': 'audio/ogg', 'wav': 'audio/wav', 'amr': 'audio/amr',
    'mp4': 'video/mp4', 'webm': 'video/webm',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  };
  return m[ext] ?? 'application/octet-stream';
}

/// Images, PDF, sons et vidéos s'ouvrent dans un nouvel onglet ;
/// les autres fichiers (Word, Excel…) sont téléchargés.
Future<void> webOpenBytes(Uint8List bytes, String name, {String? mime}) async {
  final type = mime ?? _mimeOf(name);
  final url = html.Url.createObjectUrlFromBlob(html.Blob([bytes], type));
  final viewable = type.startsWith('image/') ||
      type.startsWith('audio/') ||
      type.startsWith('video/') ||
      type == 'application/pdf';
  final a = html.AnchorElement(href: url)..target = '_blank';
  if (!viewable) a.download = name;
  html.document.body?.append(a);
  a.click();
  a.remove();
  Future.delayed(const Duration(minutes: 2), () => html.Url.revokeObjectUrl(url));
}

/// Petites données gardées dans le navigateur (ex. lettre de l'ordinateur).
String? webGetItem(String key) {
  try {
    return html.window.localStorage[key];
  } catch (_) {
    return null;
  }
}

void webSetItem(String key, String value) {
  try {
    html.window.localStorage[key] = value;
  } catch (_) {}
}

String webUserAgent() {
  try {
    return html.window.navigator.userAgent.toLowerCase();
  } catch (_) {
    return '';
  }
}
