import 'dart:convert';
import 'dart:typed_data';

/// Decodes a base64 string. Top-level, so it can run through `compute`.
Uint8List decodeBase64ToBytes(String data) {
  return base64Decode(data);
}

/// Reads an Odoo binary field (`image_1920`, `image_128`, ...) as base64.
///
/// Odoo 17 to 19 return a base64 string. Odoo 20 returns a map with the
/// base64 text under `content`, next to `size` and `filename`. All of them
/// return `false` for an empty field. Returns the base64 text for either shape and
/// `''` for anything else.
///
/// Writes take a plain base64 string on every version, Odoo 20 included.
String odooBinaryToBase64(dynamic value) {
  if (value is String) return value;
  if (value is Map && value['content'] is String) {
    return value['content'] as String;
  }
  return '';
}
