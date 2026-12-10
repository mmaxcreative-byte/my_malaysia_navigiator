import 'dart:typed_data';
import 'dart:ui' as ui;

/// Lukis ikon anak panah navigasi sebagai PNG,
/// untuk dijadikan ikon lokasi di peta.
Future<Uint8List?> buildArrowPuck({
  int size = 112,
  ui.Color fill = const ui.Color(0xFF00BEFF),
}) async {
  try {
    final s = size.toDouble();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);

    // Anak panah V8.1: biru terang dengan siluet arah yang lebih padat.
    // Ruang di sekeliling ikon mengurangkan pertindihan semasa Mapbox putar.
    final path = ui.Path()
      ..moveTo(s * 0.50, s * 0.06)
      ..lineTo(s * 0.82, s * 0.84)
      ..lineTo(s * 0.50, s * 0.67)
      ..lineTo(s * 0.18, s * 0.84)
      ..close();

    canvas.drawShadow(path, const ui.Color(0xFF002A65), 10, false);
    canvas.drawCircle(ui.Offset(s * .5, s * .52), s * .30,
        ui.Paint()..color = const ui.Color(0x3300CFFF));
    canvas.drawPath(
      path,
      ui.Paint()
        ..color = fill
        ..style = ui.PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      ui.Paint()
        ..color = const ui.Color(0xFFFFFFFF)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = s * 0.045
        ..strokeJoin = ui.StrokeJoin.round,
    );

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(size, size);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  } catch (_) {
    return null;
  }
}
