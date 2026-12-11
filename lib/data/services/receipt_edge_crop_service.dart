import 'dart:math' as math;
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

class ReceiptEdgeCropService {
  const ReceiptEdgeCropService();

  static const defaultCorners = <Offset>[
    Offset(0.08, 0.08),
    Offset(0.92, 0.08),
    Offset(0.92, 0.92),
    Offset(0.08, 0.92),
  ];

  List<Offset>? detectLiveBoundsFromLuma(
    CameraImage image, {
    required int rotationDegrees,
  }) {
    if (image.planes.isEmpty || image.width < 8 || image.height < 8) {
      return null;
    }
    final plane = image.planes.first;
    final pixelStride = plane.bytesPerPixel ?? 1;
    final isBgra = image.format.group == ImageFormatGroup.bgra8888;
    final sampleScale = math.max(
      1,
      math.max(image.width ~/ 180, image.height ~/ 240),
    );
    final width = (image.width + sampleScale - 1) ~/ sampleScale;
    final height = (image.height + sampleScale - 1) ~/ sampleScale;
    if (width < 8 || height < 8) return null;
    final luma = Uint8List(width * height);
    for (var y = 0; y < height; y++) {
      final sourceY = math.min(y * sampleScale, image.height - 1);
      final rowStart = sourceY * plane.bytesPerRow;
      for (var x = 0; x < width; x++) {
        final sourceX = math.min(x * sampleScale, image.width - 1);
        final index = rowStart + sourceX * pixelStride;
        if (index + (isBgra ? 2 : 0) >= plane.bytes.length) return null;
        luma[y * width + x] = isBgra
            ? (0.114 * plane.bytes[index] +
                      0.587 * plane.bytes[index + 1] +
                      0.299 * plane.bytes[index + 2])
                  .round()
            : plane.bytes[index];
      }
    }

    final border = <int>[];
    for (var x = 0; x < width; x += 2) {
      border
        ..add(luma[x])
        ..add(luma[(height - 1) * width + x]);
    }
    for (var y = 0; y < height; y += 2) {
      border
        ..add(luma[y * width])
        ..add(luma[y * width + width - 1]);
    }
    final borderMean = border.reduce((a, b) => a + b) / border.length;
    final threshold = (borderMean + 20).clamp(145, 225).round();
    final visited = Uint8List(width * height);
    final queue = Int32List(width * height);
    var bestArea = 0;
    var best = <int>[0, 0, 0, 0];

    for (var y = 1; y < height - 1; y++) {
      for (var x = 1; x < width - 1; x++) {
        final start = y * width + x;
        if (visited[start] != 0 || luma[start] < threshold) continue;
        var head = 0;
        var tail = 0;
        var minX = x;
        var maxX = x;
        var minY = y;
        var maxY = y;
        visited[start] = 1;
        queue[tail++] = start;
        while (head < tail) {
          final index = queue[head++];
          final px = index % width;
          final py = index ~/ width;
          minX = math.min(minX, px);
          maxX = math.max(maxX, px);
          minY = math.min(minY, py);
          maxY = math.max(maxY, py);
          if (px > 0) {
            final next = index - 1;
            if (visited[next] == 0 && luma[next] >= threshold) {
              visited[next] = 1;
              queue[tail++] = next;
            }
          }
          if (px + 1 < width) {
            final next = index + 1;
            if (visited[next] == 0 && luma[next] >= threshold) {
              visited[next] = 1;
              queue[tail++] = next;
            }
          }
          if (py > 0) {
            final next = index - width;
            if (visited[next] == 0 && luma[next] >= threshold) {
              visited[next] = 1;
              queue[tail++] = next;
            }
          }
          if (py + 1 < height) {
            final next = index + width;
            if (visited[next] == 0 && luma[next] >= threshold) {
              visited[next] = 1;
              queue[tail++] = next;
            }
          }
        }
        final boxWidth = maxX - minX + 1;
        final boxHeight = maxY - minY + 1;
        final area = boxWidth * boxHeight;
        final aspect = boxWidth / boxHeight;
        if (tail >= 16 &&
            area > bestArea &&
            area >= width * height * 0.10 &&
            aspect >= 0.2 &&
            aspect <= 2.2 &&
            minX > 0 &&
            minY > 0 &&
            maxX < width - 1 &&
            maxY < height - 1) {
          bestArea = area;
          best = [minX, minY, maxX, maxY];
        }
      }
    }
    if (bestArea == 0) return null;
    final corners = <Offset>[
      Offset(best[0] / width, best[1] / height),
      Offset((best[2] + 1) / width, best[1] / height),
      Offset((best[2] + 1) / width, (best[3] + 1) / height),
      Offset(best[0] / width, (best[3] + 1) / height),
    ];
    return switch ((rotationDegrees % 360 + 360) % 360) {
      90 => [
        _rotateClockwise(corners[3]),
        _rotateClockwise(corners[0]),
        _rotateClockwise(corners[1]),
        _rotateClockwise(corners[2]),
      ],
      180 => [
        _rotateHalfTurn(corners[2]),
        _rotateHalfTurn(corners[3]),
        _rotateHalfTurn(corners[0]),
        _rotateHalfTurn(corners[1]),
      ],
      270 => [
        _rotateCounterClockwise(corners[1]),
        _rotateCounterClockwise(corners[2]),
        _rotateCounterClockwise(corners[3]),
        _rotateCounterClockwise(corners[0]),
      ],
      _ => corners,
    };
  }

  Offset _rotateClockwise(Offset point) => Offset(1 - point.dy, point.dx);
  Offset _rotateHalfTurn(Offset point) => Offset(1 - point.dx, 1 - point.dy);
  Offset _rotateCounterClockwise(Offset point) =>
      Offset(point.dy, 1 - point.dx);

  Future<List<Offset>> detectReceiptBounds(Uint8List imageBytes) async {
    final values = await compute(_detectBounds, imageBytes);
    return List<Offset>.generate(
      4,
      (index) => Offset(values[index * 2], values[index * 2 + 1]),
      growable: false,
    );
  }

  Future<Uint8List> cropSelectedRegion(
    Uint8List imageBytes,
    List<Offset> normalizedCorners,
  ) async {
    if (normalizedCorners.length != 4) {
      throw ArgumentError.value(
        normalizedCorners.length,
        'normalizedCorners.length',
        'Exactly four corners are required.',
      );
    }
    final points = normalizedCorners
        .map(
          (point) => <double>[
            point.dx.clamp(0.0, 1.0).toDouble(),
            point.dy.clamp(0.0, 1.0).toDouble(),
          ],
        )
        .toList(growable: false);
    return compute(_cropRegion, <Object>[imageBytes, points]);
  }
}

List<double> _detectBounds(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null || decoded.width < 2 || decoded.height < 2) {
    return _defaultBounds();
  }
  final oriented = img.bakeOrientation(decoded);
  final scale = math.min(
    1.0,
    math.min(400 / oriented.width, 600 / oriented.height),
  );
  final sample = scale < 1
      ? img.copyResize(
          oriented,
          width: (oriented.width * scale).round().clamp(1, 400),
          height: (oriented.height * scale).round().clamp(1, 600),
          interpolation: img.Interpolation.average,
        )
      : oriented;
  final width = sample.width;
  final height = sample.height;
  if (width < 2 || height < 2) return _defaultBounds();

  final borderValues = <int>[];
  for (var x = 0; x < width; x += 2) {
    borderValues
      ..add(_luminance(sample.getPixel(x, 0)))
      ..add(_luminance(sample.getPixel(x, height - 1)));
  }
  for (var y = 0; y < height; y += 2) {
    borderValues
      ..add(_luminance(sample.getPixel(0, y)))
      ..add(_luminance(sample.getPixel(width - 1, y)));
  }
  if (borderValues.isEmpty) return _defaultBounds();
  final borderMean =
      borderValues.reduce((left, right) => left + right) / borderValues.length;
  final threshold = (borderMean + 22).clamp(160, 225).round();
  final visited = Uint8List(width * height);
  final queue = Int32List(width * height);
  var bestArea = 0;
  var bestBox = <int>[0, 0, width - 1, height - 1];

  for (var startY = 1; startY < height - 1; startY++) {
    for (var startX = 1; startX < width - 1; startX++) {
      final start = startY * width + startX;
      if (visited[start] != 0 ||
          _luminance(sample.getPixel(startX, startY)) < threshold) {
        continue;
      }
      var head = 0;
      var tail = 0;
      var minX = startX;
      var maxX = startX;
      var minY = startY;
      var maxY = startY;
      visited[start] = 1;
      queue[tail++] = start;

      while (head < tail) {
        final index = queue[head++];
        final x = index % width;
        final y = index ~/ width;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
        final neighbors = <int>[
          if (x > 0) index - 1,
          if (x + 1 < width) index + 1,
          if (y > 0) index - width,
          if (y + 1 < height) index + width,
        ];
        for (final next in neighbors) {
          if (visited[next] != 0) continue;
          final nextX = next % width;
          final nextY = next ~/ width;
          if (_luminance(sample.getPixel(nextX, nextY)) < threshold) continue;
          visited[next] = 1;
          queue[tail++] = next;
        }
      }

      final boxWidth = maxX - minX + 1;
      final boxHeight = maxY - minY + 1;
      final boxArea = boxWidth * boxHeight;
      final aspect = boxWidth / boxHeight;
      if (tail >= 12 &&
          boxArea > bestArea &&
          boxArea >= width * height * 0.05 &&
          aspect >= 0.22 &&
          aspect <= 2.4 &&
          minX > 0 &&
          minY > 0 &&
          maxX < width - 1 &&
          maxY < height - 1) {
        bestArea = boxArea;
        bestBox = [minX, minY, maxX, maxY];
      }
    }
  }
  if (bestArea == 0) return _defaultBounds();

  return <double>[
    bestBox[0] / width,
    bestBox[1] / height,
    (bestBox[2] + 1) / width,
    bestBox[1] / height,
    (bestBox[2] + 1) / width,
    (bestBox[3] + 1) / height,
    bestBox[0] / width,
    (bestBox[3] + 1) / height,
  ];
}

int _luminance(img.Pixel pixel) =>
    (0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b).round();

List<double> _defaultBounds() => const [
  0.08,
  0.08,
  0.92,
  0.08,
  0.92,
  0.92,
  0.08,
  0.92,
];

Uint8List _cropRegion(List<Object> args) {
  final bytes = args[0] as Uint8List;
  final normalized = (args[1] as List)
      .map(
        (point) =>
            (point as List).map((value) => (value as num).toDouble()).toList(),
      )
      .toList();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Unsupported image data.');
  final source = img.bakeOrientation(decoded);
  final corners = normalized
      .map(
        (point) => <double>[
          point[0] * (source.width - 1),
          point[1] * (source.height - 1),
        ],
      )
      .toList(growable: false);

  var width =
      (((_distance(corners[0], corners[1]) +
                      _distance(corners[3], corners[2])) /
                  2)
              .round())
          .clamp(1, source.width * 2);
  var height =
      (((_distance(corners[0], corners[3]) +
                      _distance(corners[1], corners[2])) /
                  2)
              .round())
          .clamp(1, source.height * 2);
  if (width > 1 && width.isOdd) width--;
  if (height > 1 && height.isOdd) height--;
  if (width * height > 24000000) {
    throw ArgumentError('The selected crop is too large to process.');
  }

  final homography = _destinationToSource(corners, width, height);
  final output = img.Image(width: width, height: height, numChannels: 3);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final denominator = homography[6] * x + homography[7] * y + 1;
      if (denominator.abs() < 1e-8) continue;
      final sourceX =
          (homography[0] * x + homography[1] * y + homography[2]) / denominator;
      final sourceY =
          (homography[3] * x + homography[4] * y + homography[5]) / denominator;
      output.setPixel(x, y, _sampleBilinear(source, sourceX, sourceY));
    }
  }
  return Uint8List.fromList(img.encodeJpg(output, quality: 92));
}

double _distance(List<double> a, List<double> b) {
  final dx = a[0] - b[0];
  final dy = a[1] - b[1];
  return math.sqrt(dx * dx + dy * dy);
}

List<double> _destinationToSource(
  List<List<double>> sourceCorners,
  int width,
  int height,
) {
  final destination = <List<double>>[
    [0, 0],
    [width - 1.0, 0],
    [width - 1.0, height - 1.0],
    [0, height - 1.0],
  ];
  final matrix = <List<double>>[];
  for (var i = 0; i < 4; i++) {
    final u = destination[i][0];
    final v = destination[i][1];
    final x = sourceCorners[i][0];
    final y = sourceCorners[i][1];
    matrix
      ..add([u, v, 1, 0, 0, 0, -x * u, -x * v, x])
      ..add([0, 0, 0, u, v, 1, -y * u, -y * v, y]);
  }
  for (var column = 0; column < 8; column++) {
    var pivot = column;
    for (var row = column + 1; row < 8; row++) {
      if (matrix[row][column].abs() > matrix[pivot][column].abs()) {
        pivot = row;
      }
    }
    final temp = matrix[column];
    matrix[column] = matrix[pivot];
    matrix[pivot] = temp;
    final divisor = matrix[column][column];
    if (divisor.abs() < 1e-10) {
      throw ArgumentError('The selected corners do not form a valid area.');
    }
    for (var index = column; index <= 8; index++) {
      matrix[column][index] /= divisor;
    }
    for (var row = 0; row < 8; row++) {
      if (row == column) continue;
      final factor = matrix[row][column];
      for (var index = column; index <= 8; index++) {
        matrix[row][index] -= factor * matrix[column][index];
      }
    }
  }
  return List<double>.generate(8, (index) => matrix[index][8]);
}

img.ColorRgb8 _sampleBilinear(img.Image source, double x, double y) {
  final px = x.clamp(0.0, source.width - 1.0);
  final py = y.clamp(0.0, source.height - 1.0);
  final x0 = px.floor();
  final y0 = py.floor();
  final x1 = (x0 + 1).clamp(0, source.width - 1);
  final y1 = (y0 + 1).clamp(0, source.height - 1);
  final dx = px - x0;
  final dy = py - y0;
  final p00 = source.getPixel(x0, y0);
  final p10 = source.getPixel(x1, y0);
  final p01 = source.getPixel(x0, y1);
  final p11 = source.getPixel(x1, y1);
  int interpolate(num a, num b, num c, num d) =>
      (a * (1 - dx) * (1 - dy) +
              b * dx * (1 - dy) +
              c * (1 - dx) * dy +
              d * dx * dy)
          .round()
          .clamp(0, 255);
  return img.ColorRgb8(
    interpolate(p00.r, p10.r, p01.r, p11.r),
    interpolate(p00.g, p10.g, p01.g, p11.g),
    interpolate(p00.b, p10.b, p01.b, p11.b),
  );
}
