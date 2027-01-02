// The one call the app makes to OpenAI, with the key of this phone: a photo of a
// package or of a supplier's invoice, or a product's typed name. Nothing of the
// pharmacy's records goes but the company names and categories of a prompt.
// tool/no_write_guard.sh holds this file to this one request.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const openAiModel = 'gpt-6-luna';
const _wait = Duration(seconds: 90);

class AiError implements Exception {
  const AiError(this.message, [this.status = 0]);
  final String message;

  /// -1: there was no answer at all (no network).
  final int status;
  @override
  String toString() => message;
}

/// Sends one request and gives back the status and the body; tests replace it.
typedef OpenAiSend = Future<({int status, String body})> Function(String key, String json);

Future<({int status, String body})> _post(String key, String json) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final uri = Uri.https('api.openai.com', '/v1/chat/completions');
    final req = await http.openUrl('POST', uri);
    // the key in a header, never in the address
    req.headers.set('authorization', 'Bearer $key');
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(json));
    final res = await req.close();
    return (status: res.statusCode, body: await res.transform(utf8.decoder).join());
  } finally {
    http.close(force: true);
  }
}

OpenAiSend openAiSend = _post;

String _words(int status, String body) {
  final low = body.toLowerCase();
  if (status == 401) return 'مفتاح OpenAI غير صحيح أو ملغى.';
  if (low.contains('insufficient_quota')) return 'انتهى رصيد حساب OpenAI. أضف رصيداً من صفحة Billing.';
  if (status == 429) return 'الطلبات كثيرة الآن. انتظر قليلاً ثم أعد المحاولة.';
  if (status == 403) return 'الوصول مرفوض من OpenAI. تحقق من صلاحيات المفتاح أو من توفر الخدمة في بلدك.';
  if (status == 404) return 'النموذج غير متاح لهذا المفتاح.';
  if (status == 413) return 'الصورة كبيرة جداً على الطلب.';
  if (status >= 500) return 'خدمة OpenAI مزدحمة الآن. أعد المحاولة بعد دقائق.';
  return 'تعذّرت القراءة ($status).';
}

String _textOf(String body) {
  final data = jsonDecode(body) as Map;
  final choice = (data['choices'] as List?)?.firstOrNull as Map?;
  final text = (choice?['message'] as Map?)?['content'];
  if (text is! String || text.isEmpty) throw const AiError('لم يُرجع النموذج نتيجة. جرّب صورة أوضح.');
  return text;
}

/// The model's answer to [prompt] (and the [jpeg] photo).
Future<String> askOpenAi({required String key, required String prompt, Uint8List? jpeg}) async {
  String body(bool json) => jsonEncode({
        'model': openAiModel,
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': prompt},
              if (jpeg != null) {'type': 'image_url', 'image_url': {'url': 'data:image/${jpeg.length > 1 && jpeg[0] == 0x89 && jpeg[1] == 0x50 ? 'png' : 'jpeg'};base64,${base64Encode(jpeg)}'}},
            ]
          }
        ],
        if (json) 'response_format': {'type': 'json_object'},
      });

  try {
    var res = await openAiSend(key, body(true)).timeout(_wait);
    // refused with the JSON setting: asked without it
    if (res.status == 400) res = await openAiSend(key, body(false)).timeout(_wait);
    // a busy service is asked once more
    if (res.status >= 500) {
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      res = await openAiSend(key, body(true)).timeout(_wait);
    }
    if (res.status == 200) return _textOf(res.body);
    throw AiError(_words(res.status, res.body), res.status);
  } on TimeoutException {
    throw const AiError('لم يصل رد من OpenAI خلال 90 ثانية.', -1);
  } on IOException {
    throw const AiError('تعذّر الاتصال بـ OpenAI. تحقق من الإنترنت.', -1);
  } on FormatException {
    throw const AiError('لم يُرجع النموذج نتيجة مفهومة. جرّب مرة أخرى.');
  }
}
