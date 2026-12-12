import 'dart:typed_data';

/// Sur téléphone : jamais utilisé.
Future<void> webOpenBytes(Uint8List bytes, String name, {String? mime}) async {}

String? webGetItem(String key) => null;
void webSetItem(String key, String value) {}

String webUserAgent() => '';
