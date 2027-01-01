import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:file_picker/file_picker.dart';
import 'timeline.dart';
import 'rider.dart';

import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

import 'launch.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';

import 'push.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

part 'partner.dart';
part 'owner.dart';
part 'delivered.dart';

typedef RowData = Map<String, dynamic>;
const rose = Color(0xff86243d);
const ink = Color(0xff341521);
String money(num n) => '₹${(n / 100).toStringAsFixed(n % 100 == 0 ? 0 : 2)}';

class SessionExpired implements Exception {
  @override
  String toString() => 'Please sign in again.';
}

class StoreApi {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  String? token;
  static const base = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:5000',
  );
  Future<dynamic> request(String path, [RowData? body, String? method]) async {
    final req = await client.openUrl(
      method ?? (body == null ? 'GET' : 'POST'),
      Uri.parse('$base/api/$path'),
    );
    if (token != null) req.headers.set('Authorization', 'Bearer $token');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close().timeout(const Duration(seconds: 25));
    final data = jsonDecode(
      await utf8.decodeStream(res).timeout(const Duration(seconds: 15)),
    );
    if (res.statusCode == 401 && token != null) throw SessionExpired();
    if (res.statusCode >= 400) throw Exception(data['message']);
    return data;
  }
}

void main() => runApp(
  MaterialApp(
    title: 'COSMOS',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xfffff9fc),
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: Color(0xfff6d5e3),
        height: 70,
      ),
      colorScheme: ColorScheme.fromSeed(seedColor: rose, primary: rose),
      scaffoldBackgroundColor: const Color(0xfffff9fc),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(44, 50)),
      ),
    ),
    home: const BoutiqueLaunch(child: Shop()),
  ),
);

class Shop extends StatefulWidget {
  const Shop({super.key, this.source});
  final StoreApi? source;
  @override
  State<Shop> createState() => _Shop();
}

class _Shop extends State<Shop> {
  late final api = widget.source ?? StoreApi();
  final alerts = OrderAlerts();
  final search = TextEditingController(),
      phone = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(),
      street = TextEditingController(),
      pin = TextEditingController(),
      note = TextEditingController();
  final cart = <String, RowData>{};
  List<RowData> products = [], orders = [];
  RowData store = {}, user = {};
  String issue = '', key = '';
  int tab = 0, page = 0, version = 0;
  bool busy = false,
      loading = false,
      more = false,
      signup = false,
      savedOnly = false;
  Timer? debounce, poll, retrySignIn;
  bool hidePassword = true, restoring = false;
  @override
  void initState() {
    super.initState();
    street.addListener(changedAddress);
    pin.addListener(changedAddress);
    if (widget.source == null) {
      restoring = true;
      unawaited(restore());
    }
    load();
    poll = Timer.periodic(const Duration(seconds: 12), (_) {
      if ((tab == 2 || tab == 4 || pendingDelivery.isNotEmpty) && user['role']=='customer' && !busy) track();
    });
  }

  @override
  void dispose() {
    debounce?.cancel();
    alerts.stop();
    retrySignIn?.cancel();
    poll?.cancel();
    api.client.close(force: true);
    for (final c in [search, phone, password, name, street, pin, note]) {
      c.dispose();
    }
    super.dispose();
  }

  String message(Object e) => e is SocketException || e is TimeoutException
      ? 'Cannot reach the store. Check your connection.'
      : e.toString().replaceFirst('Exception: ', '');
  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      issue = '';
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => issue = message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<RowData> sections = [];
  String selected = '';
  String sectionQuery(RowData value) => Uri(
    queryParameters: {
      'category': value['category'] as String,
      'sub': value['sub'] as String? ?? '',
    },
  ).query;
  Future<void> fetchSections() async {
    try {
      final data = List<RowData>.from(await api.request('categories'));
      if (mounted) setState(() => sections = data);
    } catch (_) {
      /* The full catalogue remains usable while offline. */
    }
  }

  String sortBy = '';
  final Map<String, String> sorts = {
    '': 'Featured',
    'low': 'Price: low to high',
    'high': 'Price: high to low',
  };
  String labelFor(RowData s) => s['label'].toString().split(' / ').last;
  void browse(String query) {
    debounce?.cancel();
    selected = query;
    savedOnly = false;
    load();
  }

  String categoryArt(String label) {
    final key = label.toLowerCase();
    if (key.contains('perfume') || key.contains('fragrance')) return 'mist';
    if (key.contains('hair')) return 'shampoo';
    if (key.contains('lip')) return 'lip';
    if (key.contains('wash') || key.contains('clean')) return 'cleanser';
    if (key.contains('eye')) return 'kohl';
    if (key.contains('nail')) return 'lacquer';
    if (key.contains('sun')) return 'lacquer';
    if (key.contains('moist') || key.contains('skin')) return 'serum';
    return key == 'body' ? 'shampoo' : 'blush';
  }

  Widget sectionPicker() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      children: [
        for (final s in <RowData>[
          {'label': 'All'},
          ...sections,
        ])
          categoryTile(
            labelFor(s),
            s.containsKey('category') ? sectionQuery(s) : '',
          ),
      ],
    ),
  );
  Widget categoryTile(String label, String query) {
    final active = selected == query;
    return InkWell(
      onTap: () => browse(query),
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 78,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 61,
              height: 61,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: active ? rose : const Color(0xffefdee5),
                  width: active ? 2 : 1,
                ),
              ),
              child: ClipOval(
                child: query.isEmpty
                    ? ColoredBox(
                        color: active ? rose : const Color(0xffffeaf2),
                        child: Icon(
                          Icons.grid_view_rounded,
                          color: active ? Colors.white : rose,
                        ),
                      )
                    : Image.asset(
                        'assets/${categoryArt(label)}.jpg',
                        fit: BoxFit.cover,
                      ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: active ? rose : ink,
                fontSize: 11,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget categoryMenu() => IconButton(
    tooltip: 'Browse categories',
    icon: const Icon(Icons.grid_view_rounded),
    onPressed: () {
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          children: [
            title('Shop by category'),
            for (final s in <RowData>[
              {'label': 'All products'},
              ...sections,
            ])
              ListTile(
                leading: CircleAvatar(
                  backgroundImage: AssetImage(
                    'assets/${categoryArt(labelFor(s))}.jpg',
                  ),
                ),
                title: Text(s['label']),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.pop(ctx);
                  search.clear();
                  browse(s.containsKey('category') ? sectionQuery(s) : '');
                },
              ),
          ],
        ),
      );
    },
  );
  List<RowData> deals = [];
  int offerVersion = 0;
  Future<void> fetchOffers() async {
    final seq = ++offerVersion;
    try {
      final rows = List<RowData>.from(await api.request('offers')).where((p) =>
        p['regular'] is int && p['price'] is int && p['stock'] is int &&
        p['stock'] > 0 && p['products'] is List && p['name'] is String &&
        p['variant'] is String && p['caption'] is String).toList();
      if (mounted && seq == offerVersion) setState(() => deals = rows);
    } catch (_) {
      if (mounted && seq == offerVersion) setState(() => deals = []);
    }
  }

  Widget offerRail() => LayoutBuilder(builder: (context, bounds) =>
    SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final deal in deals) Container(
        width: bounds.maxWidth * (deals.length > 1 ? .93 : 1.0),
        margin: const EdgeInsets.only(right:12,bottom:16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(colors: deal['theme']=='forest'
            ? const [Color(0xff103e39),Color(0xff39776b)]
            : deal['theme']=='plum' ? const [Color(0xff362149),Color(0xff805183)]
            : const [Color(0xff56152f),Color(0xffa44960)])),
        child: DefaultTextStyle(style:const TextStyle(color:Colors.white,height:1.35),child:Column(
          crossAxisAlignment: CrossAxisAlignment.start, children:[
          Text("COMBO OFFER  ·  SAVE ${money(deal['regular']-deal['price'])}",style:const TextStyle(color:Color(0xffffdfbd),fontWeight:FontWeight.bold,fontSize:12)),
          const SizedBox(height:8),
          Text(deal['name'],style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold,fontFamily:'serif')),
          if(deal['caption']!='') Text(deal['caption']),
          const SizedBox(height:10),
          Wrap(spacing:6,runSpacing:6,children:[for(final p in deal['products'])
            ClipRRect(borderRadius:BorderRadius.circular(10),child:SizedBox.square(dimension:52,child:art(p,fit:BoxFit.contain,pixels:150)))]),
          const SizedBox(height:10),
          Text(deal['variant'],maxLines:2,overflow:TextOverflow.ellipsis),
          const SizedBox(height:10),
          Wrap(spacing:12,crossAxisAlignment:WrapCrossAlignment.center,children:[
            Text(money(deal['price']),style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
            Text(money(deal['regular']),style:const TextStyle(decoration:TextDecoration.lineThrough)),
          ]),
          FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.white,foregroundColor:rose),
            onPressed:()=>showModalBottomSheet<void>(context:context,isScrollControlled:true,useSafeArea:true,builder:(ctx){
              final n=(cart[deal['_id']]?['qty']??0) as int;
              return SingleChildScrollView(padding:const EdgeInsets.all(22),child:Column(mainAxisSize:MainAxisSize.min,children:[
                Text(deal['name'],style:Theme.of(ctx).textTheme.titleLarge),
                for(final p in deal['products']) ListTile(contentPadding:EdgeInsets.zero,
                  leading:SizedBox.square(dimension:44,child:art(p,fit:BoxFit.contain,pixels:140)),
                  title:Text("${p['qty']} × ${p['name']}"),subtitle:Text(p['variant'])),
                FilledButton(onPressed:n>=deal['stock']?null:(){quantity(deal,n+1);Navigator.pop(ctx);},
                  child:Text(n>=deal['stock']?'Already in bag':"Add combo · ${money(deal['price'])}"))
              ]));
            }),child:const Text('View combo →'))
        ])))
      ])));

  Widget feature() {
    final picks = sections.where((s) => s['sub'] != null).toList();
    final edits = picks.isEmpty ? sections : picks;
    if (edits.isEmpty) return campaign();
    final slides = [...edits]
      ..sort(
        (a, b) =>
            (b['sub'] == 'perfume' ? 1 : 0) - (a['sub'] == 'perfume' ? 1 : 0),
      );
    return SizedBox(
      height: 160,
      child: PageView.builder(
        key: const PageStorageKey('beauty-edits'),
        itemCount: min(4, slides.length),
        itemBuilder: (context, i) {
          final s = slides[i], label = labelFor(s);
          final photo = i == 0 ? 'campaign' : categoryArt(label);
          final heading =
              {
                'Perfume': 'Find your\nsignature scent',
                'Body Wash': 'Bath time\nrituals',
                'Moisturizer': 'Daily\nhydration',
                'Sunscreen': 'Everyday\nsun care',
              }[label] ??
              label;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Material(
              clipBehavior: Clip.antiAlias,
              borderRadius: BorderRadius.circular(18),
              color: rose,
              child: InkWell(
                onTap: () => browse(sectionQuery(s)),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: Image.asset(
                          'assets/$photo.jpg',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            const Color(0xff490c25),
                            const Color(0xff711838),
                            rose.withAlpha(0),
                          ],
                          stops: const [0, .38, .76],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      top: 19,
                      bottom: 16,
                      right: 100,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'THE BEAUTY EDIT',
                            style: kicker.copyWith(
                              fontSize: 9,
                              color: const Color(0xffffdacf),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                heading,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 29,
                                  fontFamily: 'serif',
                                  height: 1.08,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              'Shop now  →',
                              style: TextStyle(
                                color: rose,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      bottom: 12,
                      right: 13,
                      child: Row(
                        children: [
                          for (var n = 0; n < min(4, slides.length); n++)
                            Container(
                              width: n == i ? 16 : 5,
                              height: 5,
                              margin: const EdgeInsets.only(left: 4),
                              decoration: BoxDecoration(
                                color: n == i ? Colors.white : Colors.white60,
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget sorting() => PopupMenuButton<String>(
    tooltip: 'Sort products',
    initialValue: sortBy,
    onSelected: (v) {
      sortBy = v;
      load();
    },
    itemBuilder: (_) => [
      for (final e in sorts.entries)
        PopupMenuItem(value: e.key, child: Text(e.value)),
    ],
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: const Color(0xfff8e8ee),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.swap_vert, size: 16, color: rose),
          Text(
            sortBy == ''
                ? ' Sort'
                : sortBy == 'low'
                ? ' Price ↑'
                : ' Price ↓',
            style: const TextStyle(
              fontSize: 12,
              color: rose,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> load([bool next = false]) async {
    if (!next && (sections.isEmpty || search.text.isEmpty && selected.isEmpty))
      unawaited(fetchSections());
    if (!next && search.text.isEmpty && selected.isEmpty) unawaited(fetchOffers());
    final id = ++version;
    setState(() {
      loading = true;
      issue = '';
    });
    try {
      final n = next ? page + 1 : 0;
      final result = await Future.wait([
        api.request('store'),
        api.request(
          'products?page=$n&$selected&sort=$sortBy&q=${Uri.encodeQueryComponent(search.text.trim())}',
        ),
      ]);
      if (!mounted || id != version) return;
      final items = List<RowData>.from(result[1]);
      setState(() {
        store = result[0];
        page = n;
        more = items.length == 32;
        products = [if (next) ...products, ...items];
      });
    } catch (e) {
      if (mounted && id == version) setState(() => issue = message(e));
    } finally {
      if (mounted && id == version) setState(() => loading = false);
    }
  }

  void quantity(RowData p, int amount) {
    final id = p['_id'];
    if (amount > p['stock']) return;
    setState(() {
      key = '';
      if (amount < 1) {
        cart.remove(id);
      } else {
        cart[id] = {...p, 'qty': amount};
      }
    });
  }

  static const pictures = {
    'Velvet Lip Colour': 'lip',
    'Dew Serum': 'serum',
    'Satin Blush': 'blush',
    'Soft Kohl': 'kohl',
    'Petal Mist': 'mist',
    'Milk Cleanser': 'cleanser',
    'Gloss Lacquer': 'lacquer',
    'Silk Shampoo': 'shampoo',
  };
  static const tones = {
    'Rosewood': 0xff943336,
    'Cherry': 0xffbf153b,
    'Nude': 0xffba7763,
    'Apricot': 0xffe68965,
    'Peony': 0xffcf617b,
    'Black': 0xff221f25,
    'Brown': 0xff684535,
    'Berry': 0xff851934,
    'Coral': 0xffda5147,
  };
  Widget art(RowData p, {BoxFit fit = BoxFit.cover, int pixels = 640}) {
    final file = p['brand'] == 'COSMOS' ? pictures[p['name']] : null;
    final remote = p['image'] as String? ?? '';
    Widget fallback() => file == null
        ? ColoredBox(
            color: const Color(0xfff5e7e1),
            child: Center(
              child: Icon(Icons.local_florist_outlined, size: 36, color: rose),
            ),
          )
        : Image.asset('assets/$file.jpg', fit: fit, semanticLabel: p['name']);
    return remote.isEmpty
        ? fallback()
        : Image.network(
            remote,
            fit: fit,
            cacheWidth: pixels,
            semanticLabel: p['name'],
            errorBuilder: (_, e, s) => fallback(),
          );
  }

  Widget swatch(String name) => Container(
    width: 16,
    height: 16,
    decoration: BoxDecoration(
      color: Color(tones[name]!),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.black12),
    ),
  );
  void choose(List<RowData> variants) {
    var p = variants.firstWhere(
      (v) => v['stock'] > 0,
      orElse: () => variants.first,
    );
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: const Color(0xfffffaf7),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) {
          final full = (cart[p['_id']]?['qty'] ?? 0) >= p['stock'];
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: min(320.0, MediaQuery.sizeOf(ctx).height * .35),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: art(p, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    "${p['brand']}   /   ${p['category']}".toUpperCase(),
                    style: kicker,
                  ),
                  title(p['name']),
                  TextButton.icon(
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Share on WhatsApp'),
                    onPressed: () async {
                      final link = Uri.parse(
                        StoreApi.base,
                      ).replace(pathSegments: ['p', p['_id']]);
                      final text =
                          "${p['brand']} · ${p['name']} (${p['variant']})\n$link";
                      try {
                        if (await launchUrl(
                          Uri.https('wa.me', '/', {'text': text}),
                          mode: LaunchMode.externalApplication,
                        ))
                          return;
                      } catch (_) {}
                      await Clipboard.setData(
                        ClipboardData(text: link.toString()),
                      );
                      if (ctx.mounted)
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(content: Text('Product link copied')),
                        );
                    },
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final v in variants)
                        ChoiceChip(
                          avatar: tones.containsKey(v['variant'])
                              ? swatch(v['variant'])
                              : null,
                          label: Text(v['variant']),
                          selected: v == p,
                          onSelected: (_) => change(() => p = v),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    p['stock'] == 0 ? 'Out of stock' : 'In stock · COD or UPI',
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: full
                        ? null
                        : () {
                            quantity(p, (cart[p['_id']]?['qty'] ?? 0) + 1);
                            Navigator.pop(ctx);
                          },
                    child: Text(
                      full
                          ? (p['stock'] == 0
                                ? 'Unavailable'
                                : 'Bag limit reached')
                          : "Add to bag   ·   ${money(p['price'])}",
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  static const kicker = TextStyle(
    fontSize: 11,
    color: rose,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.5,
  );
  Widget title(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 23,
        color: ink,
        fontFamily: 'serif',
        height: 1.15,
      ),
    ),
  );
  Widget campaign() => Container(
    margin: const EdgeInsets.only(top: 18, bottom: 4),
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      color: const Color(0xff470d18),
    ),
    child: Stack(
      children: [
        Positioned.fill(
          child: Align(
            alignment: Alignment.centerRight,
            child: AspectRatio(
              aspectRatio: 1,
              child: Image.asset('assets/campaign.jpg', fit: BoxFit.cover),
            ),
          ),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xff430919),
                  Color(0xff550e1d),
                  Color(0x00550e1d),
                ],
                stops: [0, .36, .66],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 4, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'THE BEAUTY EDIT',
                style: kicker.copyWith(
                  color: const Color(0xffffd6c4),
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Petals &\npigment',
                style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 32,
                  color: Colors.white,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'COSMOS   /   01',
                style: TextStyle(
                  color: Color(0xffefc5ad),
                  letterSpacing: 1.6,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget productTile(List<RowData> list) {
    final p = list.first;
    final available = list.any((v) => v['stock'] > 0);
    final colors = list.where((v) => tones.containsKey(v['variant'])).toList();
    final minPrice = list.map((p) => p['price'] as int).reduce(min);
    final different = list.any((v) => v['price'] != minPrice);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xffefdee5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => choose(list),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(
                        child: SizedBox.square(
                          key: ValueKey('thumb-${p['_id']}'),
                          dimension: 88,
                          child: art(p, fit: BoxFit.contain, pixels: 264),
                        ),
                      ),
                      if (user.isNotEmpty)
                        Positioned(
                          right: 6,
                          top: 6,
                          child: IconButton.filledTonal(
                            tooltip: 'Save product',
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withAlpha(230),
                            ),
                            onPressed: () => save(p),
                            icon: Icon(
                              user['saved'].contains(p['_id'])
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              color: rose,
                              size: 19,
                            ),
                          ),
                        ),
                      if (!available)
                        const Align(
                          alignment: Alignment.bottomCenter,
                          child: ColoredBox(
                            color: Colors.white,
                            child: Text('Sold out'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                p['brand'].toString().toUpperCase(),
                style: kicker,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                p['name'],
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: ink,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              if (colors.isNotEmpty)
                Row(
                  children: [
                    for (final v in colors.take(4))
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: swatch(v['variant']),
                      ),
                  ],
                )
              else
                Text(
                  list.length > 1 ? '${list.length} sizes' : p['variant'],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      "${different ? 'From ' : ''}${money(minPrice)}",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: available ? rose : Colors.black12,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  !available
                      ? 'Out of stock'
                      : list.length > 1
                      ? 'Choose option'
                      : 'View product',
                  maxLines: 1,
                  style: TextStyle(
                    color: available ? Colors.white : ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget home() {
    final groups = <String, List<RowData>>{};
    for (final p in products) {
      if (savedOnly && !(user['saved'] ?? []).contains(p['_id'])) continue;
      (groups["${p['brand']}|${p['name']}"] ??= []).add(p);
    }
    final cards = groups.values.toList();
    final width = MediaQuery.sizeOf(context).width - 32;
    final count = (width / 170).floor().clamp(2, 5);
    final tileWidth = (width - 14 * (count - 1)) / count;
    return RefreshIndicator(
      onRefresh: load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (store.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.delivery_dining_outlined,
                          size: 19,
                          color: rose,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            store['open'] == true
                                ? "About ${store['minutes']} min   ·   COD or UPI"
                                : 'Store currently closed',
                            style: const TextStyle(color: ink, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                TextField(
                  controller: search,
                  onChanged: (_) {
                    debounce?.cancel();
                    debounce = Timer(const Duration(milliseconds: 320), load);
                  },
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Search products, brands, shades',
                    suffixIcon: IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        search.clear();
                        debounce?.cancel();
                        load();
                      },
                    ),
                  ),
                ),
                if (sections.isNotEmpty) sectionPicker(),
                if (search.text.isEmpty && !savedOnly && selected.isEmpty)
                  deals.isEmpty ? feature() : offerRail(),
                Row(
                  children: [
                    Expanded(
                      child: title(
                        savedOnly
                            ? 'Saved'
                            : search.text.isNotEmpty
                            ? 'Search results'
                            : selected.isEmpty
                            ? 'Explore beauty'
                            : sections
                                      .where((e) => sectionQuery(e) == selected)
                                      .map(labelFor)
                                      .firstOrNull ??
                                  'Products',
                      ),
                    ),
                    sorting(),
                  ],
                ),
                if (loading) const LinearProgressIndicator(),
                if (!loading && cards.isEmpty)
                  const Text('No matches on this page.'),
              ],
            ),
          ),
          SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: count.toInt(),
              mainAxisExtent:
                  min(tileWidth, 96.0) +
                  154 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
              crossAxisSpacing: 14,
              mainAxisSpacing: 12,
            ),
            itemCount: cards.length,
            itemBuilder: (ctx, i) => productTile(cards[i]),
          ),
          SliverToBoxAdapter(
            child: more
                ? TextButton(
                    onPressed: loading ? null : () => load(true),
                    child: const Text('Load more'),
                  )
                : const SizedBox(height: 22),
          ),
        ],
      ),
    );
  }

  Widget field(
    TextEditingController c,
    String label, {
    bool secret = false,
    bool numeric = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: TextField(
      controller: c,
      obscureText: secret && hidePassword,
      autofillHints: secret
          ? [signup ? AutofillHints.newPassword : AutofillHints.password]
          : c == phone
          ? [AutofillHints.telephoneNumberNational]
          : null,
      keyboardType: numeric ? TextInputType.phone : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: secret
            ? const Icon(Icons.lock_outline)
            : c == phone
            ? const Icon(Icons.phone_outlined)
            : null,
        suffixIcon: secret
            ? IconButton(
                tooltip: hidePassword ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => hidePassword = !hidePassword),
                icon: Icon(
                  hidePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              )
            : null,
      ),
    ),
  );
  Widget button(String label, Future<void> Function() fn) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: FilledButton(
      onPressed: busy ? null : () => run(fn),
      child: Text(label),
    ),
  );
  static const vault = FlutterSecureStorage();
  Future<void> restore() async {
    if (!mounted || user.isNotEmpty) return;
    try {
      final token = await vault.read(key: 'session');
      if (token == null || !mounted || user.isNotEmpty) return;
      final probe = StoreApi()..token = token;
      try {
        final result = await probe.request('me');
        if (mounted && !busy && user.isEmpty) {
          await signedIn({'token': token, 'user': result}, persist: false);
        } else if (mounted && user.isEmpty) {
          retrySignIn = Timer(const Duration(seconds: 3), restore);
        }
      } finally {
        probe.client.close(force: true);
      }
    } on SessionExpired {
      await vault.delete(key: 'session');
    } catch (_) {
      if (mounted && user.isEmpty) {
        issue = 'Unable to restore your account. Retrying when online.';
        retrySignIn = Timer(const Duration(seconds: 12), restore);
      }
    } finally {
      if (mounted) setState(() => restoring = false);
    }
  }

  Future<void> googleLogin() async {
    final random = Random.secure();
    final verifier = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final challenge = sha256.convert(utf8.encode(verifier)).toString();
    const scheme = 'com.cosmosshop.cosmos';
    final url = Uri.parse(
      StoreApi.base,
    ).replace(path: '/customer.html', fragment: challenge);
    if (url.scheme != 'https')
      throw Exception('Google sign-in requires a secure store connection.');
    try {
      final callback = Uri.parse(
        await FlutterWebAuth2.authenticate(
          url: url.toString(),
          callbackUrlScheme: scheme,
        ),
      );
      final code = callback.queryParameters['code'];
      if (callback.scheme != scheme || callback.host != 'login' || code == null)
        throw Exception('Please try Google sign-in again.');
      await signedIn(
        await api.request('auth/customer/exchange', {
          'mobileRoles': true,
          'ownerDesk': true,
          'verifier': verifier,
          'code': code,
        }),
      );
    } on PlatformException catch (e) {
      if (e.code != 'CANCELED')
        throw Exception('Unable to open Google. Try phone sign-in.');
    }
  }

  Future<void> signedIn(RowData r, {bool persist = true}) async {
    if (!['driver', 'owner', 'customer'].contains(r['user']['role']))
      throw Exception('Please use the staff dashboard.');
    if (!mounted) return;
    retrySignIn?.cancel();
    issue = '';
    hidePassword = true;
    api.token = r['token'];
    if (persist && widget.source == null) {
      try {
        await vault.write(key: 'session', value: api.token);
      } catch (_) {
        issue = 'Sign in again when you reopen the app.';
      }
    }
    if (!mounted) return;
    user = r['user'];
    if (user['role'] != 'customer') {
      tab = 0;
      cart.clear();
      orders = [];
      password.clear();
      return;
    }
    if (widget.source == null)
      unawaited(
        alerts.start(
          (token) async {
            await api.request('devices', {'token': token});
          },
          () {
            if (!mounted) return;
            unawaited(track());
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Your order has been updated.')),
            );
          },
          () {
            if (mounted)
              setState(
                () => issue =
                    'Push notifications unavailable. Check Orders for updates.',
              );
          },
        ),
      );
    password.clear();
    name.text = user['name'];
    phone.text = user['phone'] ?? '';
    if (user['addresses'].isNotEmpty) {
      final a = user['addresses'][0];
      street.text = a['street'];
      pin.text = a['pin'];
    }
    if (tab == 2 || tab == 4) {await track();} else if(widget.source==null){unawaited(track());}
  }

  Widget login() => AutofillGroup(
    child: ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 30),
      children: [
        Center(
          child: Text(
            signup ? 'Create your account' : 'Welcome back',
            style: const TextStyle(
              fontSize: 29,
              fontWeight: FontWeight.w600,
              fontFamily: 'serif',
              color: ink,
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Save favourites and follow your orders.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: busy ? null : () => run(googleLogin),
          icon: const Icon(Icons.account_circle_outlined),
          label: const Text('Continue with Google'),
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.white,
            minimumSize: const Size(44, 50),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Owners and riders use their approved Google account.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Expanded(child: Divider()),
              Text('   or use your phone   '),
              Expanded(child: Divider()),
            ],
          ),
        ),
        if (signup) field(name, 'Full name'),
        field(phone, 'Mobile number', numeric: true),
        field(
          password,
          signup ? 'Password · 8+ characters' : 'Password',
          secret: true,
        ),
        button(signup ? 'Register' : 'Sign in', () async {
          final b = {
            'phone': phone.text.trim(),
            'name': name.text.trim(),
            'password': password.text.trim(),
          };
          if (signup) {
            await api.request('auth/signup', b);
            signup = false;
          }
          final r = await api.request('auth/login', b);
          await signedIn(r);
        }),
        TextButton(
          onPressed: () => setState(() {
            signup = !signup;
            hidePassword = true;
            password.clear();
            issue = '';
          }),
          child: Text(
            signup ? 'Already registered? Sign in' : 'Create account',
          ),
        ),
      ],
    ),
  );
  Future<void> save(RowData p) => run(() async {
    final ids = List<String>.from(user['saved']);
    if (!ids.remove(p['_id'])) ids.add(p['_id']);
    user = await api.request('me', {'saved': ids}, 'PUT');
  });
  bool locationAsked = false;
  Position? fix;
  bool usePin = false, upi = false;
  void changedAddress() {
    if (usePin && mounted) setState(() => usePin = false);
  }

  String locationHint = '';
  Future<void> locate() async {
    locationAsked = true;
    fix = null;
    usePin = false;
    await run(() async {
      setState(() => locationHint = 'Finding your delivery address…');
      try {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw Exception(
            'Turn on location services or enter your address below.',
          );
        }
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied)
          permission = await Geolocator.requestPermission();
        if (permission != LocationPermission.always &&
            permission != LocationPermission.whileInUse) {
          throw Exception(
            'Allow location in Settings or enter your address below.',
          );
        }
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best,
            timeLimit: Duration(seconds: 15),
          ),
        );
        if (position.accuracy > 0 &&
            position.accuracy <= 50 &&
            DateTime.now().difference(position.timestamp).inSeconds.abs() < 60)
          fix = position;
        final places = await placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        ).timeout(const Duration(seconds: 10));
        if (!mounted) return;
        final place = places.first;
        final line =
            [
                  place.street,
                  place.subLocality,
                  place.locality,
                  place.administrativeArea,
                ]
                .whereType<String>()
                .map((v) => v.trim())
                .where((v) => v.isNotEmpty)
                .toSet()
                .join(', ');
        if (line.isEmpty) throw StateError('No street');
        street.text = line;
        pin.text = place.postalCode?.trim() ?? '';
        locationHint = fix == null
            ? 'Weak GPS. Retry outdoors or enter your address manually.'
            : 'Check the PIN and add your house or flat number before ordering.';
      } catch (e) {
        locationHint = e.toString().startsWith('Exception: ')
            ? message(e)
            : 'Could not locate your address. Enter it below or retry.';
      }
    });
  }

  Widget address() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      title('Deliver to'),
      OutlinedButton.icon(
        onPressed: busy ? null : locate,
        icon: const Icon(Icons.my_location),
        label: const Text('Use current location'),
      ),
      if (locationHint.isNotEmpty) Text(locationHint),
      for (final a in user['addresses'])
        ActionChip(
          label: Text(a['street'], overflow: TextOverflow.ellipsis),
          onPressed: () {
            setState(() {
              locationHint = '';
              fix = null;
              usePin = false;
            });
            street.text = a['street'];
            pin.text = a['pin'];
          },
        ),
      field(name, 'Name'),
      field(street, 'House, street, landmark, city'),
      field(pin, 'PIN code', numeric: true),
      if (fix != null)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: usePin,
          onChanged: busy ? null : (v) => setState(() => usePin = v == true),
          title: Text(
            'I am at the delivery address. Send this GPS pin to the rider (accuracy about ${fix!.accuracy.ceil()} m).',
          ),
        ),
      TextButton(
        onPressed: busy
            ? null
            : () => run(() async {
                if (street.text.trim().isEmpty ||
                    name.text.trim().isEmpty ||
                    !RegExp(r'^\d{6}$').hasMatch(pin.text.trim()))
                  throw Exception('Enter your name, street and six-digit PIN.');
                if (user['addresses'].length >= 12 &&
                    !user['addresses'].any(
                      (a) => a['street'] == street.text.trim(),
                    ))
                  throw Exception(
                    'Remove a saved address before adding another.',
                  );
                final addresses = [
                  {'street': street.text.trim(), 'pin': pin.text.trim()},
                  ...user['addresses'].where(
                    (a) => a['street'] != street.text.trim(),
                  ),
                ];
                user = await api.request('me', {
                  'addresses': addresses,
                  'name': name.text.trim(),
                }, 'PUT');
                locationHint = 'Saved as your default address.';
              }),
        child: const Text('Save address'),
      ),
    ],
  );
  Widget bag() {
    if (!locationAsked &&
        user.isNotEmpty &&
        cart.isNotEmpty &&
        street.text.isEmpty &&
        !busy) {
      locationAsked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            tab == 1 &&
            user.isNotEmpty &&
            street.text.isEmpty &&
            !busy)
          locate();
      });
    }
    final sum = cart.values.fold<int>(
      0,
      (s, p) => s + (p['price'] as int) * (p['qty'] as int),
    );
    final fee = store['fee'] ?? 0;
    return ListView(
      children: [
        title('Shopping bag'),
        if (cart.isEmpty) ...[
          const SizedBox(height: 60),
          const Icon(Icons.shopping_bag_outlined, size: 64, color: rose),
          const SizedBox(height: 18),
          const Center(child: Text('Your bag is empty')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => setState(() => tab = 0),
            child: const Text('Explore beauty'),
          ),
        ],
        for (final p in cart.values)
          Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox.square(dimension: 64, child: art(p)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p['name'],
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(p['variant']),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Text(money(p['price'] * p['qty'])),
                      const Spacer(),
                      IconButton(
                        onPressed: () => quantity(p, p['qty'] - 1),
                        icon: const Icon(Icons.remove),
                      ),
                      Text("${p['qty']}"),
                      IconButton(
                        onPressed: () => quantity(p, p['qty'] + 1),
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (cart.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xfff9eaf0),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                for (final entry in {
                  'Products': sum,
                  'Delivery': fee,
                  'Total': sum + fee,
                }.entries) ...[
                  if (entry.key == 'Total') const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(entry.key),
                      Text(
                        money(entry.value),
                        style: TextStyle(
                          fontWeight: entry.key == 'Total'
                              ? FontWeight.bold
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (user.isEmpty)
            button('Sign in to checkout', () async {
              tab = 3;
            })
          else ...[
            address(),
            field(phone, 'Delivery mobile number', numeric: true),
            field(note, 'Delivery instructions (optional)'),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('COD')),
                ButtonSegment(value: true, label: Text('UPI QR')),
              ],
              selected: {upi},
              onSelectionChanged: busy
                  ? null
                  : (s) => setState(() => upi = s.first),
            ),
            Text(
              upi
                  ? 'Pay ${money(sum + fee)} in Orders after store approval.'
                  : 'Pay ${money(sum + fee)} on delivery.',
            ),
            button(upi ? 'Place UPI order' : 'Place COD order', () async {
              if (key.isEmpty)
                key =
                    '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
              final result = await api.request('orders', {
                'key': key,
                'method': upi ? 'UPI' : 'COD',
                'fee': fee,
                'address': {
                  'name': name.text,
                  if (usePin && fix != null)
                    'gps': {
                      'lat': fix!.latitude,
                      'lng': fix!.longitude,
                      'accuracy': fix!.accuracy,
                    },
                  'street': street.text,
                  'pin': pin.text,
                  'note': note.text,
                  'phone': phone.text.trim(),
                },
                'items': cart.values
                    .map(
                      (p) => {
                        'sku': p['_id'],
                        'qty': p['qty'],
                        'price': p['price'],
                      },
                    )
                    .toList(),
              });
              cart.clear();
              key = '';
              fix = null;
              usePin = false;
              orders = [result];
              tab = 4;
              note.clear();
              await track();
              await load();
            }),
          ],
        ],
      ],
    );
  }

  Widget payment(RowData o) {
    final qr = o['qr'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          "UPI · ${money(o['total'])} · ${o['payment']}",
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        if (o['utr'] != null) SelectableText("UTR ${o['utr']}"),
        if (qr != null) ...[
          if (o['payment'] == 'Check UTR')
            const Text('Check the reference. Do not pay twice.')
          else ...[
            Image.memory(
              base64Decode(qr.split(',').last),
              height: 235,
              fit: BoxFit.contain,
            ),
            const SelectableText(
              'SHILPA RUDRAPPA KOMPANNAVAR\nkompannavar@nyes',
            ),
            TextButton(
              onPressed: () async {
                await FilePicker.platform.saveFile(
                  fileName: "${o['_id']}.png",
                  bytes: base64Decode(qr.split(',').last),
                );
              },
              child: const Text('Save QR for your UPI app'),
            ),
          ],
          button('Enter UTR', () async {
            String ref = '';
            final utr = await showDialog<String>(
              context: context,
              builder: (ctx) => StatefulBuilder(
                builder: (ctx, update) => AlertDialog(
                  title: const Text('UPI reference'),
                  content: TextField(
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    maxLength: 12,
                    decoration: const InputDecoration(
                      labelText: '12-digit UTR',
                    ),
                    onChanged: (v) => update(() => ref = v.trim()),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: RegExp(r'^[0-9]{12}$').hasMatch(ref)
                          ? () => Navigator.pop(ctx, ref)
                          : null,
                      child: const Text('Submit for review'),
                    ),
                  ],
                ),
              ),
            );
            if (utr == null) return;
            await api.request("orders/${o['_id']}", {
              'status': 'Submit UTR',
              'utr': utr,
            });
            await track();
          }),
        ],
      ],
    );
  }

  int requestId = 0;
  final pendingDelivery = <String>{};
  Future<void> track() async {
    final id = ++requestId;
    final token = api.token;
    try {
      final activeOnly = tab == 4;
      var rows = List<RowData>.from(await api.request(activeOnly ? 'orders?delivery=active' : 'orders'));
      if (!mounted || id != requestId || token != api.token) return;
      if(activeOnly && pendingDelivery.any((key)=>!rows.any((o)=>o['_id']==key))){
        final recent = List<RowData>.from(await api.request('orders'));
        if (!mounted || id != requestId || token != api.token) return;
        rows = [...rows, ...recent.where((o)=>pendingDelivery.contains(o['_id']) &&
          ['Delivered','Rejected','Cancelled','Failed'].contains(o['status']))];
      }
      final delivered = rows.any((o)=>o['status']=='Delivered' && pendingDelivery.contains(o['_id']));
      pendingDelivery
        ..clear()
        ..addAll(rows.where((o)=>['Placed','Accepted','Packed','Assigned','On the way','Arriving soon'].contains(o['status'])).map((o)=>o['_id'] as String));
      setState(() {orders = rows; issue = '';});
      if(delivered && user['role']=='customer') deliverySuccess(context, rider:false);
    } catch (e) {
      if (mounted) setState(() => issue = message(e));
    }
  }

  Widget orderProduct(RowData line) {
    final match = products.where((p) => p['_id'] == line['sku']).firstOrNull;
    final product = <String, dynamic>{...?match, ...line};
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox.square(
              dimension: 48,
              child: art(product, fit: BoxFit.contain, pixels: 144),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line['name'],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                Text(
                  "${line['qty']} × ${line['variant']}",
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget history() => RefreshIndicator(
    onRefresh: track,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        title('Your orders'),
        if (orders.isEmpty) const Text('No recent orders.'),
        for(final o in orders) receipt(o),
      ],
    ),
  );

  Widget receipt(RowData o) {
    final lines = List<RowData>.from(o['items']);
    final events = o['history'] as List;
    final date = events.isEmpty ? '' : dateLabel(events.last['at']);
    final urgent = o['otp']!=null || o['qr']!=null || o['status']=='Placed';
    return Card(color:Colors.white,
            child: ExpansionTile(
              key: PageStorageKey<String>(o['_id'].toString()+urgent.toString()),
              initiallyExpanded: urgent,
              shape: const Border(),
              tilePadding: const EdgeInsets.symmetric(horizontal:12,vertical:6),
              childrenPadding:const EdgeInsets.fromLTRB(16,0,16,14),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              leading:lines.isEmpty?null:ClipRRect(borderRadius:BorderRadius.circular(8),
                child:SizedBox.square(dimension:48,child:art(lines.first,fit:BoxFit.contain,pixels:144))),
              title: Text("${o['status']} · $date",style:TextStyle(fontSize:14,fontWeight:FontWeight.bold,color:o['status']=='Delivered'?const Color(0xff166749):ink)),
              subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                if(lines.isNotEmpty) Text(lines.first['name'],maxLines:1,overflow:TextOverflow.ellipsis),
                Text("${money(o['total'])}${lines.length>1?' · +${lines.length-1} more':''}",style:const TextStyle(fontWeight:FontWeight.w600)),
              ]),
              children: [
                  SelectableText(o['_id']),
                  if (o["payment"] != null)
                    payment(o)
                  else
                    Text("COD · ${money(o['total'])} · ${o['cash']}"),

                  if (o['discount'] != null) Text("Combo savings · ${money(o['discount'])}"),
                  for (final p in o['items']) orderProduct(p),
                  const Divider(),
                  OrderTimeline(o['history']),
                  if (o['otp'] != null) ...[
                    title("Delivery code · ${o['otp']}"),
                    const Text('Share only when receiving your items.'),
                    button("Call ${o['driverName']}", () async {
                      await launchUrl(Uri.parse("tel:${o['driverPhone']}"));
                    }),
                  ],
                  if (o['status'] == 'Placed')
                    button('Cancel order', () async {
                      await api.request("orders/${o['_id']}", {
                        'status': 'Cancelled',
                      });
                      await track();
                    }),
              ],
            ),
          );
  }
  void navigate(int i) {
    if (busy) return;
    setState(() {
      tab = i;
      issue = '';
    });
    if ((i == 2 || i == 4) && user.isNotEmpty) track();
  }

  Widget panel(List<Widget> children, {bool dark = false}) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: dark ? null : Colors.white,
      gradient: dark
          ? const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff471024), Color(0xff962e50)],
            )
          : null,
      border: dark ? null : Border.all(color: const Color(0xfff0e2e7)),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  Widget shortcut(
    IconData icon,
    String label,
    VoidCallback open, {
    String? detail,
  }) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: CircleAvatar(
      radius: 19,
      backgroundColor: const Color(0xffffedf3),
      child: Icon(icon, color: rose, size: 20),
    ),
    title: Text(
      label,
      style: const TextStyle(
        fontWeight: FontWeight.w600,
        color: ink,
        fontSize: 15,
      ),
    ),
    subtitle: detail == null ? null : Text(detail),
    trailing: const Icon(Icons.chevron_right, color: rose),
    onTap: open,
  );
  Future<void> editName() async {
    var value = user['name'].toString();
    final next = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit profile'),
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Full name'),
          onChanged: (v) => value = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (value.trim().isNotEmpty) Navigator.pop(ctx, value.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || next == null) return;
    await run(() async {
      user = await api.request('me', {'name': next}, 'PUT');
      name.text = user['name'];
    });
  }

  Future<void> manageAddress(int i, bool remove) async {
    final list = List.from(user['addresses']);
    final entry = list.removeAt(i);
    if (remove) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Remove address?'),
          content: Text(entry['street']),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    } else {
      list.insert(0, entry);
    }
    await run(() async {
      user = await api.request('me', {'addresses': list}, 'PUT');
      if (!remove || street.text == entry['street']) {
        street.text = list.isEmpty ? '' : list.first['street'];
        pin.text = list.isEmpty ? '' : list.first['pin'];
        locationHint = '';
      }
    });
  }

  Widget account() {
    final display = user['name'].toString().trim();
    final places = user['addresses'] as List;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 10),
      children: [
        panel([
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: const Color(0xffffe8db),
                child: Text(
                  display.isEmpty
                      ? 'C'
                      : display.characters.first.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 28,
                    fontFamily: 'serif',
                    color: rose,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'MY PROFILE',
                      style: TextStyle(
                        color: Color(0xffffd4df),
                        letterSpacing: 2,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      display,
                      style: const TextStyle(
                        fontFamily: 'serif',
                        fontSize: 24,
                        color: Colors.white,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit profile',
                onPressed: editName,
                icon: const Icon(
                  Icons.edit_outlined,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ],
          ),
          const Divider(color: Colors.white24, height: 30),
          for (final contact in [user['email'], user['phone']])
            if (contact != null && contact != '')
              Text(
                contact,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
        ], dark: true),
        panel([
          const Text('MY SHOPPING', style: kicker),
          shortcut(
            Icons.local_shipping_outlined,
            'Track delivery',
            () => navigate(4),
          ),
          shortcut(
            Icons.receipt_long_outlined,
            'Order history',
            () => navigate(2),
          ),
          shortcut(Icons.favorite_border, 'Wishlist', () {
            search.clear();
            selected = '';
            savedOnly = true;
            navigate(0);
            load();
          }, detail: '${user['saved'].length} saved'),
        ]),
        panel([
          const Text('ADDRESS BOOK', style: kicker),
          if (places.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Save an address for faster checkout.'),
            ),
          for (int i = 0; i < places.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                i == 0 ? Icons.home_rounded : Icons.place_outlined,
                color: rose,
              ),
              title: Text(
                i == 0 ? 'Default address' : 'Delivery address',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              subtitle: Text("${places[i]['street']} · ${places[i]['pin']}"),
              trailing: PopupMenuButton<String>(
                onSelected: (v) => manageAddress(i, v == 'remove'),
                itemBuilder: (_) => [
                  if (i > 0)
                    const PopupMenuItem(
                      value: 'default',
                      child: Text('Make default'),
                    ),
                  const PopupMenuItem(value: 'remove', child: Text('Remove')),
                ],
              ),
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            leading: const Icon(Icons.edit_location_alt_outlined, color: rose),
            title: const Text('Add or update address'),
            children: [address()],
          ),
        ]),
        if ((store['phone'] ?? '').isNotEmpty)
          panel([
            shortcut(
              Icons.support_agent,
              'Contact store',
              () => launchUrl(Uri.parse("tel:${store['phone']}")),
              detail: store['phone'],
            ),
          ]),
        TextButton.icon(
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
          onPressed: () => run(signOut),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget delivery() {
    const stages = [
      'Placed',
      'Accepted',
      'Packed',
      'Assigned',
      'On the way',
      'Arriving soon',
      'Delivered',
    ];
    final active = orders
        .where(
          (o) => stages.contains(o['status']) && o['status'] != 'Delivered',
        )
        .toList();
    return RefreshIndicator(
      onRefresh: track,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          title('My deliveries'),
          if (active.isEmpty)
            panel([
              const Icon(Icons.local_shipping_outlined, color: rose, size: 38),
              const SizedBox(height: 12),
              const Center(
                child: Text(
                  'No active deliveries',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => navigate(2),
                child: const Text('View order history'),
              ),
            ]),
          for (final o in active) ...[
            panel([
              Text(
                o['payment'] != null
                    ? 'UPI · ${money(o['total'])}'
                    : 'CASH ON DELIVERY   ·   ${money(o['total'])}',
                style: kicker.copyWith(color: const Color(0xffffd4df)),
              ),
              const SizedBox(height: 8),
              Text(
                o['status'],
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontFamily: 'serif',
                ),
              ),
              const SizedBox(height: 12),
              RiderRoute(key: ValueKey(o['_id']), status: o['status']),
              const SizedBox(height: 12),
              Text(
                "${o['address']['street']} · ${o['address']['pin']}",
                style: const TextStyle(color: Colors.white),
              ),
            ], dark: true),
            panel([
              if (o['payment'] != null) payment(o),
              const Text('DELIVERY PROGRESS', style: kicker),
              const SizedBox(height: 8),
              for (final stage in stages)
                deliveryStep(
                  o,
                  stage,
                  stages.indexOf(stage) <= stages.indexOf(o['status']),
                ),
              const Divider(),
              Text(
                o['_id'],
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
              if (o['discount'] != null) Text("Combo savings · ${money(o['discount'])}"),
                  for (final p in o['items']) orderProduct(p),
              if (o['otp'] != null) ...[
                title("Delivery code  ${o['otp']}"),
                const Text('Share only when receiving your items.'),
              ],
              if (o['driverPhone'] != null &&
                  ['On the way', 'Arriving soon'].contains(o['status']))
                shortcut(
                  Icons.call_outlined,
                  "Call ${o['driverName'] ?? 'delivery partner'}",
                  () => launchUrl(Uri.parse("tel:${o['driverPhone']}")),
                ),
              TextButton(
                onPressed: () => navigate(2),
                child: const Text('View orders'),
              ),
            ]),
          ],
          panel([
            const Text('DELIVERY DETAILS', style: kicker),
            const SizedBox(height: 12),
            Text(
              store['open'] == true
                  ? 'Usually ${store['minutes']} minutes · COD or UPI'
                  : 'Store currently closed',
            ),
            Text(
              "Delivery fee ${money(store['fee'] ?? 0)} · Minimum ${money(store['minimum'] ?? 0)}",
            ),
            if (pin.text.length == 6 && store['areas'] is List)
              Text(
                (store['areas'] as List).contains(pin.text)
                    ? 'Delivery available to ${pin.text}'
                    : 'Outside delivery area: ${pin.text}',
              ),
            shortcut(
              Icons.location_on_outlined,
              'Manage addresses',
              () => navigate(3),
            ),
            if ((store['phone'] ?? '').isNotEmpty)
              shortcut(
                Icons.headset_mic_outlined,
                'Call store',
                () => launchUrl(Uri.parse("tel:${store['phone']}")),
              ),
          ]),
        ],
      ),
    );
  }

  Widget deliveryStep(RowData o, String stage, bool done) {
    final event = (o['history'] as List)
        .where((h) => h['status'] == stage)
        .lastOrNull;
    final current = o['status'] == stage;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(
            current
                ? Icons.radio_button_checked
                : done
                ? Icons.check_circle
                : Icons.radio_button_unchecked,
            color: done ? rose : Colors.black26,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              stage,
              style: TextStyle(
                fontWeight: current ? FontWeight.bold : FontWeight.normal,
                color: done ? ink : Colors.black54,
              ),
            ),
          ),
          if (event != null)
            Text(timeLabel(event['at']), style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  Future<void> signOut() async {
    retrySignIn?.cancel();
    try {
      await api.request('logout', {});
    } finally {
      try {
        if (widget.source == null) await vault.delete(key: 'session');
      } catch (_) {
        issue = 'Could not clear saved sign-in.';
      }
      alerts.stop();
      api.token = null;
      user = {};
      pendingDelivery.clear();
      orders = [];
      cart.clear();
      key = '';
      savedOnly = false;
      fix = null;
      usePin = false;
      upi = false;
      locationAsked = false;
      locationHint = '';
      for (final c in [name, street, pin, note, phone, password]) {
        c.clear();
      }
      tab = 0;
    }
  }

  @override
  Widget build(BuildContext context) => user['role'] == 'owner'
      ? OwnerDesk(api: api, onExit: () => run(signOut))
      : user['role'] == 'driver'
      ? PartnerDesk(api: api, profile: user, onExit: () => run(signOut))
      : Scaffold(
          appBar: AppBar(
            centerTitle: true,
            leading: tab == 0 ? categoryMenu() : null,
            title: const Text(
              'COSMOS',
              style: TextStyle(
                fontFamily: 'serif',
                letterSpacing: 5,
                fontWeight: FontWeight.bold,
              ),
            ),
            actions: [
              if (tab == 0)
                IconButton(
                  tooltip: 'Wishlist',
                  icon: Icon(
                    savedOnly ? Icons.favorite : Icons.favorite_border,
                    color: rose,
                  ),
                  onPressed: () => setState(() {
                    if (user.isEmpty) {
                      tab = 3;
                    } else {
                      savedOnly = !savedOnly;
                    }
                  }),
                )
              else
                IconButton(
                  onPressed: () => (tab == 2 || tab == 4) && user.isNotEmpty
                      ? track()
                      : load(),
                  icon: const Icon(Icons.refresh),
                ),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  if (busy) const LinearProgressIndicator(),
                  if (issue.isNotEmpty)
                    ListTile(
                      title: Text(issue, style: const TextStyle(color: rose)),
                      trailing: IconButton(
                        onPressed: () => setState(() => issue = ''),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  Expanded(
                    child: AbsorbPointer(
                      absorbing: busy,
                      child: tab == 0
                          ? home()
                          : tab == 1
                          ? bag()
                          : user.isEmpty
                          ? (restoring
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : login())
                          : tab == 2
                          ? history()
                          : tab == 4
                          ? delivery()
                          : account(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tab == 0 && cart.isNotEmpty)
                Material(
                  color: rose,
                  child: InkWell(
                    onTap: () => setState(() => tab = 1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              money(
                                cart.values.fold<int>(
                                  0,
                                  (a, p) =>
                                      a +
                                      (p['price'] as int) * (p['qty'] as int),
                                ),
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const Text(
                            'Go to bag  →',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              NavigationBar(
                selectedIndex: tab,
                onDestinationSelected: navigate,
                destinations: [
                  const NavigationDestination(
                    icon: Icon(Icons.storefront_outlined),
                    label: 'Shop',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: cart.isNotEmpty,
                      label: Text('${cart.length}'),
                      child: const Icon(Icons.shopping_bag_outlined),
                    ),
                    label: 'Bag',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.receipt_long_outlined),
                    label: 'Orders',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    label: 'Profile',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.local_shipping_outlined),
                    label: 'Delivery',
                  ),
                ],
              ),
            ],
          ),
        );
}
