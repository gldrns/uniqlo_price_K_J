import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'product_collector.dart';

// 배포된 웹에서는 같은 주소의 Worker를 통해 최신 데이터를 수집한다.
const liveData = bool.fromEnvironment('LIVE_DATA');
const serverUrl = String.fromEnvironment(
  'DATA_URL',
  defaultValue: 'http://localhost:8080/products',
);

void main() {
  runApp(const UniqloNowApp());
}

class UniqloNowApp extends StatelessWidget {
  const UniqloNowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '유니클로 할인 가격비교',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFE60012)),
      ),
      home: const ProductPage(),
    );
  }
}

class Product {
  Product.fromJson(Map<String, dynamic> j)
      : id = j['productId'],
        name = j['name'],
        gender = j['gender'],
        tag = j['tag'],
        krBase = j['krBase'],
        krPromo = j['krPromo'],
        jpBase = j['jpBase'],
        jpBrand = j['jpBrand'],
        jpName = j['jpName'],
        image = j['image'],
        saleTypes = List<String>.from(j['saleTypes']),
        saleText = List<String>.from(j['saleText']);

  final String id, name, gender, tag;
  final int? krBase, krPromo, jpBase;
  final String? image, jpBrand, jpName;
  final List<String> saleTypes, saleText;
}

class _PriceRequestFailure implements Exception {
  const _PriceRequestFailure(this.statusCode);

  final int statusCode;
}

class ProductPage extends StatefulWidget {
  const ProductPage({super.key});

  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  List<Product> _items = [];
  String? _selectedTag; // null = 전체
  final _searchCtrl = TextEditingController();
  final _client = http.Client();
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (liveData) _load();
  }

  @override
  void dispose() {
    _client.close();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 공백 무시, 대소문자 무시
  static String _norm(String s) => s.replaceAll(RegExp(r'\s'), '').toLowerCase();

  /// 상품명(한국/일본) 또는 상품번호(E492179-000, 492179 모두 가능)에 검색어가 들어 있으면 true
  bool _matches(Product p) {
    final q = _norm(_query);
    if (q.isEmpty) return true;
    return _norm(p.name).contains(q) ||
        _norm(p.id).contains(q) ||
        (p.jpName != null && _norm(p.jpName!).contains(q));
  }
  String? _info;
  String? _dataStatus;
  String? _error;
  bool _loading = false;

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final res = await _client.get(uri).timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) throw _PriceRequestFailure(res.statusCode);
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _getUpstreamJson(String url) {
    final uri = Uri.base.resolve('/api/uniqlo').replace(
      queryParameters: {'url': url},
    );
    return _getJson(uri);
  }

  void _showProducts(Map<String, dynamic> data, String status) {
    if (!mounted) return;
    final items = (data['items'] as List).map((e) => Product.fromJson(e)).toList();
    final requestedAt = DateTime.tryParse(data['requestedAt'] as String? ?? '');
    final requestedAtKst = requestedAt?.toUtc().add(const Duration(hours: 9));
    final basis = requestedAtKst == null
        ? '${data['date']} 기준'
        : '${requestedAtKst.toIso8601String().substring(0, 16).replaceFirst('T', ' ')} 조회 (한국 시간)';
    setState(() {
      _items = items;
      if (!items.any((p) => p.tag == _selectedTag && _matches(p))) {
        _selectedTag = null;
      }
      _info = '$basis · ${data['count']}개';
      _dataStatus = status;
    });
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (liveData) {
        var partial = false;
        final data = await collect(_getUpstreamJson, onWarning: (_) => partial = true);
        _showProducts(data, partial ? '일부 가격 조회 실패' : '새로 업데이트');
      } else {
        final uri = Uri.parse(serverUrl);
        final data = await _getJson(refresh
            ? uri.replace(queryParameters: {...uri.queryParameters, 'refresh': '1'})
            : uri);
        _showProducts(data, data['fromCache'] == true ? '저장된 데이터' : '새로 업데이트');
      }
    } catch (error) {
      if (!mounted) return;
      final status = error is _PriceRequestFailure ? ' (HTTP ${error.statusCode})' : '';
      if (liveData && _info == null) {
        try {
          final backup = await _getJson(Uri.base.resolve('products.json'));
          _showProducts(backup, '저장된 데이터');
        } catch (_) {
          // 저장된 데이터도 없으면 조회 버튼을 눌러 다시 시도할 수 있다.
        }
      }
      if (mounted) {
        setState(() {
          if (liveData && _info != null) _dataStatus = '저장된 데이터';
          _error = liveData
              ? '최신 가격을 불러오지 못했어요$status. 잠시 후 다시 조회해 주세요.'
              : '로컬 서버(dart run server/server.dart)가 켜져 있는지 확인해 주세요.';
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 검색어로 먼저 거르고, 카테고리 개수도 검색 결과 기준으로 센다
    final searched = _items.where(_matches).toList();
    final tags = <String, int>{};
    for (final p in searched) {
      tags[p.tag] = (tags[p.tag] ?? 0) + 1;
    }
    final sortedTags = tags.keys.toList()..sort((a, b) => tags[b]!.compareTo(tags[a]!));
    final shown = _selectedTag == null ? searched : searched.where((p) => p.tag == _selectedTag).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('유니클로 할인 (남성·유니섹스)'),
        actions: [
          if (_items.isNotEmpty)
            IconButton(
              tooltip: '강제 새로고침',
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : () => _load(refresh: true),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                FilledButton.icon(
                  onPressed: _loading ? null : _load,
                  icon: _loading
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.search),
                  label: const Text('조회'),
                ),
                const SizedBox(width: 12),
                if (_info != null)
                  Expanded(child: Text('$_info ($_dataStatus)', style: Theme.of(context).textTheme.bodySmall)),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          if (_items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() {
                  _query = v;
                  // 검색 결과에 없는 카테고리가 선택돼 있으면 전체로
                  if (_selectedTag != null && !_items.any((p) => p.tag == _selectedTag && _matches(p))) {
                    _selectedTag = null;
                  }
                }),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  hintText: '상품명 또는 상품번호로 검색 (예: 히트텍, 492179)',
                  border: const OutlineInputBorder(),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '지우기',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() {
                            _searchCtrl.clear();
                            _query = '';
                          }),
                        ),
                ),
              ),
            ),
          if (_items.isNotEmpty)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  _tagChip('전체', searched.length, null),
                  for (final t in sortedTags) _tagChip(t, tags[t]!, t),
                ],
              ),
            ),
          if (_items.isNotEmpty && shown.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('검색 결과가 없어요.'),
            ),
          Expanded(
            child: ListView.separated(
              itemCount: shown.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) => _ProductTile(shown[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tagChip(String label, int count, String? value) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text('$label $count'),
        selected: _selectedTag == value,
        onSelected: (_) => setState(() => _selectedTag = value),
      ),
    );
  }
}

String won(int v) => '₩${_comma(v)}';
String yen(int v) => '¥${_comma(v)}';
String _comma(int v) => v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

class _ProductTile extends StatelessWidget {
  const _ProductTile(this.p);
  final Product p;

  @override
  Widget build(BuildContext context) {
    final discounted = p.krPromo != null && p.krBase != null && p.krPromo! < p.krBase!;
    return ListTile(
      leading: p.image == null
          ? const SizedBox(width: 56, child: Icon(Icons.checkroom))
          // 웹에서 유니클로 이미지는 CORS 때문에 막히므로 <img> 태그로 표시
          : Image.network(p.image!, width: 56, fit: BoxFit.cover,
              webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
              errorBuilder: (_, _, _) => const SizedBox(width: 56, child: Icon(Icons.checkroom))),
      title: Text(p.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 4,
            children: [
              for (final s in p.saleTypes) _badge(s, s == '이번주할인' ? Colors.red : Colors.orange),
              _badge(p.tag, Colors.blueGrey),
              _badge(p.gender, Colors.grey),
              Text(p.id, style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              if (discounted) ...[
                Text(won(p.krBase!),
                    style: const TextStyle(decoration: TextDecoration.lineThrough, color: Colors.grey)),
                const SizedBox(width: 6),
              ],
              Text('한국 ${p.krPromo != null ? won(p.krPromo!) : '-'}',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black)),
            ],
          ),
          Text('일본${p.jpBrand == 'GU' ? ' GU' : ''} 정가 '
              '${p.jpBase != null ? yen(p.jpBase!) : '일본 미판매/정보 없음'}'),
          if (p.saleText.isNotEmpty) Text(p.saleText.join(' · '), style: const TextStyle(fontSize: 11)),
        ],
      ),
      isThreeLine: true,
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(text, style: TextStyle(fontSize: 11, color: color)),
      );
}
