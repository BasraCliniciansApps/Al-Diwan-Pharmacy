// «صورة المادة»: what the item's save writes, and what the upload accepts.
import 'dart:typed_data';
import 'package:diwan_next/core/stock_edit.dart';
import 'package:diwan_next/data/image_upload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final intent = {'type': 'edit', 'pid': 7, 'key': 'cK', 'ts': '2026-12-31T08:00:00.000Z', 'mt': 1798700000000, 'by': 'المدير', 'uid': 'u', 'email': 'owner@demo.invalid'};
  final pub = {'id': 7, 'name': 'Item 7', 'price': 5000, 'pricing': 'manual', 'inStock': true};
  final stock = {'id': 7, 'qty': 2, 'loose': 0};

  test('a new picture: its address and a log line «الصورة», as the web quickImgUpload', () {
    const url = 'https://raw.githubusercontent.com/BasraCliniciansApps/Al-Diwan-Pharmacy/main/images/med_1798700000000.jpg';
    final c = buildStockChunk(pub: pub, stock: stock, intent: {...intent, 'edit': {'img': url}});
    expect(c.writes.first['path'], 'pharmacy_products/7');
    expect(c.writes.first['data'], containsPair('img', url));
    final log = c.writes.firstWhere((w) => '${w['path']}'.startsWith('pharmacy_log/'))['data'] as Map;
    expect(log['action'], 'edit');
    expect(log['changes'], [{'f': 'الصورة', 'from': '', 'to': url}]);
    expect(c.move, '');
    // taken off (sheetImgDelete), and the same address again is no change
    final off = buildStockChunk(pub: {...pub, 'img': url}, stock: stock, intent: {...intent, 'edit': {'img': ''}});
    expect(off.writes.first['data'], containsPair('img', ''));
    expect(() => buildStockChunk(pub: {...pub, 'img': url}, stock: stock, intent: {...intent, 'edit': {'img': url}}), throwsA(isA<StockBlocked>()));
    expect(() => buildStockChunk(pub: pub, stock: stock, intent: {...intent, 'edit': {'img': 'javascript:x'}}), throwsA(isA<StockBlocked>()));
  });

  test('the upload: new pictures of the picture folder only; a key as the web takes it', () async {
    expect(imagePath(DateTime.fromMillisecondsSinceEpoch(1798700000000)), 'images/med_1798700000000.jpg');
    expect(() => uploadImage(key: 'ghp_x', path: '../index.html', jpeg: Uint8List(1)), throwsArgumentError);
    expect(() => uploadImage(key: 'ghp_x', path: 'images/med_1.jpg', jpeg: Uint8List(1)), throwsArgumentError);
    expect(imageKeyLooksRight('ghp_abcdefghijklmnopqrstuvwxyz0123'), isTrue);
    expect(imageKeyLooksRight(' github_pat_abcdefghijklmnopqrstuvwxyz '), isTrue);
    expect(imageKeyLooksRight('hello'), isFalse);
  });

  test('«نفاذ»: the last receipt month onto the item dates, once', () {
    final c = buildStockChunk(pub: pub, stock: {...stock, 'expiryDates': ['2027-09']}, intent: {...intent, 'type': 'date', 'date': '2027-03'});
    final st = c.writes.firstWhere((w) => w['path'] == 'pharmacy_stock/7')['data'] as Map;
    expect(st['expiryDates'], ['2027-03', '2027-09']);
    expect(st['expiryDate'], '2027-03');
    expect(st.containsKey('qty'), isFalse);
    final log = c.writes.firstWhere((w) => '${w['path']}'.startsWith('pharmacy_log/'))['data'] as Map;
    expect(log['changes'], [{'f': 'تاريخ النفاذ', 'from': '', 'to': '2027-03'}]);
    expect(() => buildStockChunk(pub: pub, stock: {...stock, 'expiryDates': ['2027-03']}, intent: {...intent, 'type': 'date', 'date': '2027-03'}), throwsA(isA<StockBlocked>()));
    expect(() => buildStockChunk(pub: pub, stock: stock, intent: {...intent, 'type': 'date', 'date': '27-3'}), throwsA(isA<StockBlocked>()));
  });
}
