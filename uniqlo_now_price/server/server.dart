// 유니클로 할인 상품 로컬 서버
// 실행: dart run server/server.dart  (uniqlo_now_price 폴더에서)
// GET http://localhost:8080/products        → 캐시(오늘 날짜) 있으면 그대로, 없으면 새로 수집
// GET http://localhost:8080/products?refresh=1 → 강제 새로 수집
import 'dart:convert';
import 'dart:io';

import '../lib/product_collector.dart';

const port = 8080;

final cacheFile = File('server/data/products.json');
final client = HttpClient()..userAgent = 'Mozilla/5.0';

Future<Map<String, dynamic>> getJson(String url) async {
  final req = await client.getUrl(Uri.parse(url));
  final res = await req.close();
  final body = await res.transform(utf8.decoder).join();
  if (res.statusCode != 200) {
    throw HttpException('HTTP ${res.statusCode}: $url');
  }
  return jsonDecode(body) as Map<String, dynamic>;
}

/// 캐시가 오늘 날짜면 그대로, 아니면 새로 수집해서 저장
Future<Map<String, dynamic>> load({bool force = false}) async {
  final today = DateTime.now().toUtc().add(const Duration(hours: 9)).toIso8601String().substring(0, 10);
  if (!force && await cacheFile.exists()) {
    final cached = jsonDecode(await cacheFile.readAsString()) as Map<String, dynamic>;
    if (cached['date'] == today) return cached..['fromCache'] = true;
  }
  stdout.writeln('[${DateTime.now()}] 유니클로에서 새로 수집 중...');
  final data = await collect(getJson, onWarning: stderr.writeln);
  await cacheFile.parent.create(recursive: true);
  await cacheFile.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
  stdout.writeln('수집 완료: ${data['count']}개');
  return data..['fromCache'] = false;
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('서버 시작: http://localhost:$port/products');
  await for (final req in server) {
    req.response.headers
      ..set('Access-Control-Allow-Origin', '*')
      ..contentType = ContentType.json;
    try {
      if (req.uri.path == '/products') {
        final data = await load(force: req.uri.queryParameters['refresh'] == '1');
        req.response.write(jsonEncode(data));
      } else {
        req.response.statusCode = 404;
      }
    } catch (e) {
      stderr.writeln('에러: $e');
      req.response
        ..statusCode = 500
        ..write(jsonEncode({'error': e.toString()}));
    }
    await req.response.close();
  }
}
