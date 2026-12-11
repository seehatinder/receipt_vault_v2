import 'dart:typed_data';

import 'package:image/image.dart' as img;

Future<Uint8List> stitchReceiptImages(List<Uint8List> segments) async {
  if (segments.isEmpty) {
    throw ArgumentError('At least one receipt image is required.');
  }

  final decoded = <img.Image>[];
  for (final bytes in segments) {
    final image = img.decodeImage(bytes);
    if (image == null) {
      throw const FormatException('Could not decode a receipt image.');
    }
    decoded.add(image);
  }
  if (decoded.length == 1) return Uint8List.fromList(img.encodeJpg(decoded[0]));

  final width = decoded.first.width > 1200 ? 1200 : decoded.first.width;
  final resized = decoded.map((image) {
    if (image.width == width) return image;
    return img.copyResize(
      image,
      width: width,
      interpolation: img.Interpolation.average,
    );
  }).toList();

  final overlaps = <int>[];
  var outputHeight = resized.first.height;
  for (var index = 1; index < resized.length; index++) {
    final overlap = _findOverlap(resized[index - 1], resized[index]);
    overlaps.add(overlap);
    outputHeight += resized[index].height - overlap;
  }

  final canvas = img.Image(width: width, height: outputHeight);
  img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
  var yOffset = 0;
  img.compositeImage(canvas, resized.first, dstX: 0, dstY: 0);
  for (var index = 1; index < resized.length; index++) {
    yOffset += resized[index - 1].height - overlaps[index - 1];
    img.compositeImage(canvas, resized[index], dstX: 0, dstY: yOffset);
  }
  return Uint8List.fromList(img.encodeJpg(canvas, quality: 82));
}

int _findOverlap(img.Image upper, img.Image lower) {
  final maxOverlap =
      (upper.height < lower.height ? upper.height : lower.height) * 0.22;
  final minOverlap =
      (upper.height < lower.height ? upper.height : lower.height) * 0.04;
  if (maxOverlap < 2) return 0;

  var bestOverlap = 0;
  var bestDifference = double.infinity;
  for (
    var overlap = minOverlap.round().clamp(1, upper.height);
    overlap <= maxOverlap.round();
    overlap += 2
  ) {
    var difference = 0.0;
    var samples = 0;
    var informativeSamples = 0;
    final ySamples = 16;
    final xSamples = 32;
    for (var yIndex = 0; yIndex < ySamples; yIndex++) {
      final yInOverlap = (yIndex * (overlap - 1) / (ySamples - 1)).round();
      final upperY = upper.height - overlap + yInOverlap;
      final lowerY = yInOverlap;
      for (var xIndex = 0; xIndex < xSamples; xIndex++) {
        final x = (xIndex * (upper.width - 1) / (xSamples - 1)).round();
        final upperPixel = upper.getPixel(x, upperY);
        final lowerPixel = lower.getPixel(x, lowerY);
        difference +=
            ((upperPixel.r - lowerPixel.r).abs() +
                (upperPixel.g - lowerPixel.g).abs() +
                (upperPixel.b - lowerPixel.b).abs()) /
            3;
        if (upperPixel.r < 238 ||
            upperPixel.g < 238 ||
            upperPixel.b < 238 ||
            lowerPixel.r < 238 ||
            lowerPixel.g < 238 ||
            lowerPixel.b < 238) {
          informativeSamples++;
        }
        samples++;
      }
    }
    if (informativeSamples < samples * 0.08) continue;
    final meanDifference = difference / samples;
    if (meanDifference < bestDifference) {
      bestDifference = meanDifference;
      bestOverlap = overlap;
    }
  }

  return bestDifference <= 18 ? bestOverlap : 0;
}
