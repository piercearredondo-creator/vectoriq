import 'dart:math' as math;
import 'dart:typed_data';

enum DemoBuzz { matched, otherSound, quiet }

// Checks the two tones in our synthetic demo sample, not an insect species.
DemoBuzz analyzeDemoBuzz(Uint8List wav) {
  final data = ByteData.sublistView(wav);
  if (data.lengthInBytes < 44 ||
      data.getUint32(0) != 0x52494646 ||
      data.getUint32(8) != 0x57415645 ||
      data.getUint16(22, Endian.little) != 1 ||
      data.getUint32(24, Endian.little) != 16000 ||
      data.getUint16(34, Endian.little) != 16 ||
      data.getUint32(36) != 0x64617461) {
    throw const FormatException('Se esperaba audio WAV mono de 16 kHz.');
  }

  const frameSamples = 4000;
  const targets = [444.0, 450.0, 456.0, 888.0, 900.0, 912.0];
  final coefficients = targets
      .map((hz) => 2 * math.cos(2 * math.pi * hz / 16000))
      .toList();
  final samples =
      math.min(data.getUint32(40, Endian.little), data.lengthInBytes - 44) ~/ 2;
  var audibleFrames = 0;
  var matchedFrames = 0;

  for (var start = 0; start + frameSamples <= samples; start += frameSamples) {
    final previous = Float64List(targets.length);
    final preceding = Float64List(targets.length);
    var energy = 0.0;
    for (var i = start; i < start + frameSamples; i++) {
      final sample = data.getInt16(44 + i * 2, Endian.little) / 32768;
      energy += sample * sample;
      for (var tone = 0; tone < targets.length; tone++) {
        final current =
            sample + coefficients[tone] * previous[tone] - preceding[tone];
        preceding[tone] = previous[tone];
        previous[tone] = current;
      }
    }
    if (energy / frameSamples < 0.000002) continue;
    audibleFrames++;
    final toneShares = List.generate(targets.length, (tone) {
      final a = previous[tone], b = preceding[tone];
      return 2 *
          (a * a + b * b - coefficients[tone] * a * b) /
          (frameSamples * energy);
    });
    final fundamental = toneShares.take(3).reduce(math.max);
    final harmonic = toneShares.skip(3).reduce(math.max);
    if (fundamental >= .09 &&
        harmonic >= .035 &&
        fundamental + harmonic >= .27) {
      matchedFrames++;
    }
  }
  if (matchedFrames >= 3) return DemoBuzz.matched;
  return audibleFrames == 0 ? DemoBuzz.quiet : DemoBuzz.otherSound;
}
