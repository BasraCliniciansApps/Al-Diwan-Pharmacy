// A PDF that holds only images (the rendered pages), with the web's pvSavePdf
// geometry. Text is shaped by Flutter before it gets here.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const a4Width = 595.28, a4Height = 841.89, a4Margin = 24.0;
const _usable = a4Height - 2 * a4Margin, _contentWidth = a4Width - 2 * a4Margin;

/// One RGB (3 bytes a pixel) or grey (1) image.
class PdfImage {
  const PdfImage(this.width, this.height, this.bytes, {this.grey = false});
  final int width, height;
  final Uint8List bytes;
  final bool grey;
}

/// An image at [x],[y] (from the bottom left, in points).
class PdfPlace {
  const PdfPlace(this.image, this.x, this.y, this.w, this.h);
  final int image;
  final double x, y, w, h;
}

class PdfPage {
  const PdfPage(this.width, this.height, this.places);
  final double width, height;
  final List<PdfPlace> places;
}

/// pvSavePdf, `flow`: one tall A4 image, shrunk onto one page when it is at
/// most 1.3 pages, else cut over several.
List<PdfPage> flowPages(int image, int width, int height) {
  var w = _contentWidth;
  var h = height * w / width;
  if (h > _usable && h <= _usable * 1.3) {
    w = w * _usable / h;
    h = _usable;
  }
  final n = (h / _usable - 0.02).ceil();
  return [for (var k = 0; k < (n < 1 ? 1 : n); k++) PdfPage(a4Width, a4Height, [PdfPlace(image, (a4Width - w) / 2, a4Height - a4Margin - h + k * _usable, w, h)])];
}

/// Pages that were laid out one by one, each from the top margin.
List<PdfPage> sheetPages(List<PdfImage> images) => [
      for (final (i, im) in images.indexed)
        PdfPage(a4Width, a4Height, [PdfPlace(i, a4Margin, a4Height - a4Margin - im.height * _contentWidth / im.width, _contentWidth, im.height * _contentWidth / im.width)])
    ];

/// The narrow page of a thermal receipt; 8 dots are a millimetre.
PdfPage thermalPage(int image, int width, int height) {
  const mm = 72 / 25.4;
  final w = width / 8 * mm, h = height / 8 * mm;
  return PdfPage(w, h, [PdfPlace(image, 0, 0, w, h)]);
}

Uint8List writePdf(List<PdfImage> images, List<PdfPage> pages) {
  final out = BytesBuilder();
  final offsets = <int>[];
  void add(String s) => out.add(latin1.encode(s));
  String n(double v) => v.toStringAsFixed(2);
  // objects: 1 catalog, 2 pages, then the images, then page + content pairs
  final firstPage = 3 + images.length;
  void object(String head, [Uint8List? stream]) {
    offsets.add(out.length);
    add('${offsets.length} 0 obj\n$head\n');
    if (stream != null) {
      add('stream\n');
      out.add(stream);
      add('\nendstream\n');
    }
    add('endobj\n');
  }

  add('%PDF-1.4\n');
  out.add(const [0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);
  object('<< /Type /Catalog /Pages 2 0 R >>');
  object('<< /Type /Pages /Count ${pages.length} /Kids [${[for (var i = 0; i < pages.length; i++) '${firstPage + 2 * i} 0 R'].join(' ')}] >>');
  for (final im in images) {
    final data = Uint8List.fromList(zlib.encode(im.bytes));
    object('<< /Type /XObject /Subtype /Image /Width ${im.width} /Height ${im.height} /ColorSpace /${im.grey ? 'DeviceGray' : 'DeviceRGB'} /BitsPerComponent 8 /Filter /FlateDecode /Length ${data.length} >>', data);
  }
  for (final (i, p) in pages.indexed) {
    final used = {for (final x in p.places) x.image};
    object('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${n(p.width)} ${n(p.height)}] /Resources << /XObject << ${[for (final u in used) '/I$u ${3 + u} 0 R'].join(' ')} >> >> /Contents ${firstPage + 2 * i + 1} 0 R >>');
    final content = latin1.encode([for (final x in p.places) 'q ${n(x.w)} 0 0 ${n(x.h)} ${n(x.x)} ${n(x.y)} cm /I${x.image} Do Q'].join('\n'));
    object('<< /Length ${content.length} >>', content);
  }
  final xref = out.length;
  add('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    add('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  add('trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return out.toBytes();
}
