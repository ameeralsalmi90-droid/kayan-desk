// KAYAN VISION: weighed goods. Whole numbers only: grams for weight, the smallest coin for money.
// It checks sums and follows labels; it never prints, never changes a barcode and never adds tax to a price that has it.

/// How the source system rounds the last step.
enum KvRound { halfUp, down, up, five }

int kvDivide(int a, int b, KvRound r) => switch (r) {
      KvRound.halfUp => (a * 2 + b) ~/ (b * 2),
      KvRound.down => a ~/ b,
      KvRound.up => (a + b - 1) ~/ b,
      KvRound.five => (a * 2 + b * 5) ~/ (b * 10) * 5,
    };

/// price is for 1000 grams. A price without tax gets the tax once, here; a price with tax is left as it is.
int kvLabelTotal({required int gross, int tare = 0, required int perKg, int discount = 0, bool taxIncluded = true, int taxBasis = 1500, KvRound round = KvRound.halfUp}) {
  final net = gross - tare;
  if (net <= 0 || perKg < 0) throw const FormatException('weight');
  final goods = net * perKg - discount * 1000;
  return taxIncluded ? kvDivide(goods, 1000, round) : kvDivide(goods * (10000 + taxBasis), 10000000, round);
}

/// Units a scale or a system may send, in grams.
const kvGrams = {'g': 1, 'kg': 1000};

/// 13 digits: 2 for the kind, 5 item, 5 weight or price, 1 check. Which kinds carry what is set per shop.
class KvBarcode {
  final String item;
  final int? grams, minor;
  const KvBarcode(this.item, this.grams, this.minor);

  static bool check(String c) {
    if (!RegExp(r'^\d{13}$').hasMatch(c)) return false;
    var s = 0;
    for (var i = 0; i < 12; i++) {
      s += int.parse(c[i]) * (i.isEven ? 1 : 3);
    }
    return (10 - s % 10) % 10 == int.parse(c[12]);
  }

  static KvBarcode? read(String c, {Set<String> weight = const {'21'}, Set<String> price = const {'22'}}) {
    if (!check(c)) return null;
    final k = c.substring(0, 2), v = int.parse(c.substring(7, 12));
    if (weight.contains(k)) return KvBarcode(c.substring(2, 7), v, null);
    if (price.contains(k)) return KvBarcode(c.substring(2, 7), null, v);
    return null;
  }

  static String make(String kind, String item, int v) {
    final b = '$kind$item${'$v'.padLeft(5, '0')}';
    for (var d = 0; d < 10; d++) {
      if (check('$b$d')) return '$b$d';
    }
    throw const FormatException('barcode');
  }
}
