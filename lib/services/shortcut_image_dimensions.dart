import 'dart:typed_data';

/// Read bounded raster headers before decoding. Flutter web does not expose
/// encoded ImageDescriptor dimensions. The codec still validates the image.
(int, int) shortcutImageDimensions(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  bool at(int index, List<int> values) =>
      index + values.length <= bytes.length &&
      List.generate(values.length, (i) => bytes[index + i] == values[i])
          .every((x) => x);
  (int, int) checked(int width, int height) {
    if (width < 1 || height < 1 || width * height > 16000000) {
      throw const FormatException('Choose an image under 16 megapixels.');
    }
    return (width, height);
  }

  if (bytes.length >= 24 &&
      at(0, [137, 80, 78, 71, 13, 10, 26, 10]) &&
      at(12, [73, 72, 68, 82])) {
    return checked(data.getUint32(16), data.getUint32(20));
  }
  if (at(0, [255, 216])) {
    var p = 2;
    while (p + 3 < bytes.length) {
      if (bytes[p++] != 255)
        throw const FormatException('Invalid JPEG header.');
      while (p < bytes.length && bytes[p] == 255) {
        p++;
      }
      if (p >= bytes.length) break;
      final marker = bytes[p++];
      if (marker == 217 || marker == 218) break;
      if (marker == 1 || (marker >= 208 && marker <= 216)) continue;
      if (p + 2 > bytes.length) break;
      final length = data.getUint16(p);
      if (length < 2 || p + length > bytes.length) break;
      if (marker >= 192 &&
          marker <= 207 &&
          ![196, 200, 204].contains(marker) &&
          length >= 7) {
        return checked(data.getUint16(p + 5), data.getUint16(p + 3));
      }
      p += length;
    }
  }
  if (bytes.length >= 30 &&
      at(0, [82, 73, 70, 70]) &&
      at(8, [87, 69, 66, 80])) {
    var p = 12;
    while (p + 8 <= bytes.length) {
      final length = data.getUint32(p + 4, Endian.little), start = p + 8;
      if (length < 1 || start + length > bytes.length) break;
      if (at(p, [86, 80, 56, 88]) && length >= 10) {
        int u24(int i) => bytes[i] | bytes[i + 1] << 8 | bytes[i + 2] << 16;
        return checked(u24(start + 4) + 1, u24(start + 7) + 1);
      }
      if (at(p, [86, 80, 56, 76]) && length >= 5 && bytes[start] == 47) {
        final bits = data.getUint32(start + 1, Endian.little);
        return checked((bits & 0x3fff) + 1, ((bits >> 14) & 0x3fff) + 1);
      }
      if (at(p, [86, 80, 56, 32]) &&
          length >= 10 &&
          at(start + 3, [157, 1, 42])) {
        return checked(data.getUint16(start + 6, Endian.little) & 0x3fff,
            data.getUint16(start + 8, Endian.little) & 0x3fff);
      }
      p = start + length + (length & 1);
    }
  }
  throw const FormatException('Choose a valid PNG, JPG or WebP image.');
}
