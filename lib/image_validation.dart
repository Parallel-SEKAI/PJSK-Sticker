import 'dart:typed_data';

/// Whether [bytes] starts with the signature of a supported image format.
///
/// Custom backgrounds are copied into app storage and later decoded, so the
/// format is checked before the write instead of letting the renderer fail on
/// an unreadable file. Only PNG, JPEG, GIF and WebP are accepted.
///
/// The check is on the leading bytes the formats mandate, not on the file name
/// or the picker's claim, so a mislabelled file is still rejected.
bool isValidImageBytes(Uint8List bytes) {
  if (bytes.length < 12) return false;

  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return true;
  }

  // JPEG: FF D8 FF
  if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
    return true;
  }

  // GIF: 47 49 46 38 (GIF87a / GIF89a)
  if (bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38) {
    return true;
  }

  // WebP: "RIFF" <4-byte size> "WEBP"
  if (bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return true;
  }

  return false;
}
