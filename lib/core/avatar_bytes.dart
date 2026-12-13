import 'dart:convert';
import 'dart:typed_data';

Uint8List? decodeAvatarBase64(String? encoded) {
  if (encoded == null || encoded.isEmpty) return null;
  try {
    return base64Decode(encoded);
  } catch (_) {
    return null;
  }
}
