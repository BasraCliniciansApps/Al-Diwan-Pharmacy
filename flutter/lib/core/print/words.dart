// invoice.js numberToArabicWords and labels.js lblBits (Code 128-B), ported.
const _units = ['', 'واحد', 'اثنان', 'ثلاثة', 'أربعة', 'خمسة', 'ستة', 'سبعة', 'ثمانية', 'تسعة', 'عشرة', 'أحد عشر', 'اثنا عشر', 'ثلاثة عشر', 'أربعة عشر', 'خمسة عشر', 'ستة عشر', 'سبعة عشر', 'ثمانية عشر', 'تسعة عشر'];
const _tens = ['', '', 'عشرون', 'ثلاثون', 'أربعون', 'خمسون', 'ستون', 'سبعون', 'ثمانون', 'تسعون'];
const _hundreds = ['', 'مائة', 'مئتان', 'ثلاثمائة', 'أربعمائة', 'خمسمائة', 'ستمائة', 'سبعمائة', 'ثمانمائة', 'تسعمائة'];

String _below100(int n) {
  if (n < 20) return _units[n];
  final u = n % 10;
  return '${u != 0 ? '${_units[u]} و' : ''}${_tens[n ~/ 10]}';
}

String _group(int n) => [if (n >= 100) _hundreds[n ~/ 100], if (n % 100 != 0) _below100(n % 100)].join(' و');

String _scale(int n, String one, String two, String few, String many) {
  if (n == 1) return one;
  if (n == 2) return two;
  return '${_group(n)} ${n >= 3 && n <= 10 ? few : many}';
}

String numberToArabicWords(num value) {
  final r = value.isFinite ? (value + 0.5).floor() : 0;
  if (r <= 0) return r == 0 ? 'صفر' : '';
  if (r >= 1000000000000) return '';
  final billions = r ~/ 1000000000, millions = (r ~/ 1000000) % 1000, thousands = (r ~/ 1000) % 1000, rest = r % 1000;
  return [
    if (billions != 0) _scale(billions, 'مليار', 'ملياران', 'مليارات', 'مليار'),
    if (millions != 0) _scale(millions, 'مليون', 'مليونان', 'ملايين', 'مليون'),
    if (thousands != 0) _scale(thousands, 'ألف', 'ألفان', 'آلاف', 'ألف'),
    if (rest != 0) _group(rest),
  ].join(' و');
}

const _c128 = ['212222', '222122', '222221', '121223', '121322', '131222', '122213', '122312', '132212', '221213', '221312', '231212', '112232', '122132', '122231', '113222', '123122', '123221', '223211', '221132', '221231', '213212', '223112', '312131', '311222', '321122', '321221', '312212', '322112', '322211', '212123', '212321', '232121', '111323', '131123', '131321', '112313', '132113', '132311', '211313', '231113', '231311', '112133', '112331', '132131', '113123', '113321', '133121', '313121', '211331', '231131', '213113', '213311', '213131', '311123', '311321', '331121', '312113', '312311', '332111', '314111', '221411', '431111', '111224', '111422', '121124', '121421', '141122', '141221', '112214', '112412', '122114', '122411', '142112', '142211', '241211', '221114', '413111', '241112', '134111', '111242', '121142', '121241', '114212', '124112', '124211', '411212', '421112', '421211', '212141', '214121', '412121', '111143', '111341', '131141', '114113', '114311', '411113', '411311', '113141', '114131', '311141', '411131', '211412', '211214', '211232', '2331112'];
const barcodeQuiet = 10;

/// Bars ('1') and spaces ('0') of an invoice number. Invoice numbers are never
/// all digits, so only the web's Code 128-B branch is needed.
String code128Bits(String code) {
  final values = [104];
  var sum = 104;
  for (final c in code.codeUnits) {
    final v = c - 32;
    if (v < 0 || v > 94) continue;
    values.add(v);
    sum += v * (values.length - 1);
  }
  values
    ..add(sum % 103)
    ..add(106);
  final bits = StringBuffer();
  for (final v in values) {
    var bar = true;
    for (final w in _c128[v].split('')) {
      bits.write((bar ? '1' : '0') * int.parse(w));
      bar = !bar;
    }
  }
  return '$bits';
}
