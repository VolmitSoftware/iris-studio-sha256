part of 'noise.dart';

/// Reproduce the coordinate offsets used by VolmLib's OffsetNoiseGenerator.
/// BigInt keeps the same Java long arithmetic in browser builds. All of this
/// runs once when binding a source, never inside the grid sampling loop.
class _NoiseSeed {
  static final _multiplier = BigInt.from(0x5deece66d);
  static final _stride = BigInt.parse('9e3779b97f4a7c15', radix: 16);
  static final _first = BigInt.parse('bf58476d1ce4e5b9', radix: 16);
  static final _second = BigInt.parse('94d049bb133111eb', radix: 16);
  BigInt state;
  _NoiseSeed(BigInt seed) : state = (seed ^ _multiplier).toUnsigned(48);

  BigInt _bits(int count) {
    state = (state * _multiplier + BigInt.from(11)).toUnsigned(48);
    return state >> (48 - count);
  }

  // StudioPreview uses RNG(seed).nextParallelRNG(3245).lmax().
  static BigInt world(int seed) {
    final rng = _NoiseSeed(BigInt.from(seed) + BigInt.from(3245));
    final fraction = (rng._bits(26) << 27) + rng._bits(27);
    return (fraction << 11) - (BigInt.one << 63);
  }

  static BigInt mix(BigInt seed) {
    var x = (seed + _stride).toUnsigned(64);
    x = ((x ^ (x >> 30)) * _first).toUnsigned(64);
    x = ((x ^ (x >> 27)) * _second).toUnsigned(64);
    return x ^ (x >> 31);
  }

  int _offset() {
    const range = 65535;
    while (true) {
      final u = _bits(31).toInt();
      final value = u % range;
      if (u - value + range - 1 < 2147483648) return value - 32768;
    }
  }

  static Sample secondAxis(Sample source, BigInt seed) {
    final rng = _NoiseSeed(mix(seed));
    final dx = rng._offset(), dz = rng._offset();
    return (x, z) => source(x + dx, z + dz);
  }
}
