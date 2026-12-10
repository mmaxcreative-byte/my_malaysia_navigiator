/// Polisi kamera V8 ketika memandu. Tidak mengubah enjin laluan.
/// Jarak dan kelajuan ialah anggaran GPS yang mungkin berubah-ubah.
class DrivingCameraPolicy {
  const DrivingCameraPolicy._();

  static double zoom({
    required double speedKmh,
    required double maneuverMeters,
    double userOffset = 0,
  }) {
    final speed = speedKmh.isFinite ? speedKmh.clamp(0, 200) : 0.0;
    final distance = maneuverMeters.isFinite
        ? maneuverMeters.clamp(0, 999999)
        : 999999.0;
    var value = speed >= 90
        ? 15.2
        : speed >= 65
            ? 15.8
            : speed >= 35
                ? 16.3
                : 16.8;
    // Memperjelas persimpangan yang menghampiri, tanpa zoom melampau
    // ketika masih memandu laju di lebuh raya.
    if (distance <= 120) {
      value = speed >= 80 ? 16.2 : 17.4;
    } else if (distance <= 300) {
      value = speed >= 80 ? 15.9 : 17.0;
    } else if (distance <= 650 && speed < 65) {
      value = value < 16.7 ? 16.7 : value;
    }
    final offset = userOffset.isFinite ? userOffset.clamp(-1.0, 1.0) : 0.0;
    return (value + offset).clamp(14.5, 18.2).toDouble();
  }

  static double pitch({
    required bool show3d,
    required double maneuverMeters,
  }) {
    if (!show3d) return 0;
    if (maneuverMeters.isFinite && maneuverMeters >= 0 &&
        maneuverMeters <= 200) {
      return 48;
    }
    return 60;
  }
}
