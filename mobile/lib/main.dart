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

typedef RowData = Map<String, dynamic>;
const rose = Color(0xff86243d);
const ink = Color(0xff341521);
String money(num n) => '₹${(n / 100).toStringAsFixed(n % 100 == 0 ? 0 : 2)}';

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
        backgroundColor: Color(0xfffffaf8),
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: Color(0xfff2dcd9),
        height: 70,
      ),
      colorScheme: ColorScheme.fromSeed(seedColor: rose, primary: rose),
      scaffoldBackgroundColor: const Color(0xfffffaf8),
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
  Timer? debounce, poll;
  @override
  void initState() {
    super.initState();
    if (widget.source == null) unawaited(restore());
    load();
    poll = Timer.periodic(const Duration(seconds: 12), (_) {
      if (tab == 2 && user.isNotEmpty && !busy) track();
    });
  }

  @override
  void dispose() {
    debounce?.cancel();
    alerts.stop();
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

  Widget sectionPicker() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        for (final section in <RowData>[
          {'label': 'All'},
          ...sections,
        ])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              showCheckmark: false,
              selectedColor: rose,
              label: Text(
                section['label'],
                style: TextStyle(
                  color:
                      selected ==
                          (section.containsKey('category')
                              ? sectionQuery(section)
                              : '')
                      ? Colors.white
                      : ink,
                ),
              ),
              selected:
                  selected ==
                  (section.containsKey('category')
                      ? sectionQuery(section)
                      : ''),
              onSelected: (_) {
                selected = section.containsKey('category')
                    ? sectionQuery(section)
                    : '';
                debounce?.cancel();
                load();
              },
            ),
          ),
      ],
    ),
  );
  Future<void> load([bool next = false]) async {
    if (!next && (sections.isEmpty || search.text.isEmpty && selected.isEmpty))
      unawaited(fetchSections());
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
          'products?page=$n&$selected&q=${Uri.encodeQueryComponent(search.text.trim())}',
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
  Widget art(RowData p, {BoxFit fit = BoxFit.cover}) {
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
            cacheWidth: 640,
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
                          child: art(p),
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
                    p['stock'] == 0
                        ? 'Out of stock'
                        : 'In stock · Cash on delivery',
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: full
                        ? null
                        : () {
                            quantity(p, (cart[p['_id']]?['qty'] ?? 0) + 1);
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context)
                              ..clearSnackBars()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text("${p['name']} added"),
                                  behavior: SnackBarBehavior.floating,
                                  action: SnackBarAction(
                                    label: 'View bag',
                                    onPressed: () => setState(() => tab = 1),
                                  ),
                                ),
                              );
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
        fontSize: 26,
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
      color: Colors.transparent,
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
                    art(p),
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
              maxLines: 1,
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
                const Icon(Icons.add_circle_outline, color: rose),
              ],
            ),
          ],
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
                    padding: const EdgeInsets.only(bottom: 14),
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
                                ? "About ${store['minutes']} min   ·   Cash on delivery"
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
                  campaign(),
                Row(
                  children: [
                    Expanded(
                      child: title(
                        savedOnly
                            ? 'Saved'
                            : search.text.isNotEmpty
                            ? 'Search results'
                            : 'Shop the edit',
                      ),
                    ),
                    if (user.isNotEmpty)
                      IconButton(
                        tooltip: 'Show saved items',
                        onPressed: () => setState(() => savedOnly = !savedOnly),
                        icon: Icon(
                          savedOnly ? Icons.favorite : Icons.favorite_border,
                          color: rose,
                        ),
                      ),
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
                  tileWidth +
                  105 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
              crossAxisSpacing: 14,
              mainAxisSpacing: 18,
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
      obscureText: secret,
      keyboardType: numeric ? TextInputType.phone : TextInputType.text,
      decoration: InputDecoration(labelText: label),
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
    try {
      final token = await vault.read(key: 'session');
      if (token == null || !mounted || busy || user.isNotEmpty) return;
      final probe = StoreApi()..token = token;
      try {
        final profile = await probe.request('me');
        if (mounted && !busy && user.isEmpty) {
          await signedIn({'token': token, 'user': profile}, persist: false);
          if (mounted) setState(() {});
        }
      } finally {
        probe.client.close();
      }
    } catch (_) {
      /* Signed out or offline. Manual sign-in remains available. */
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
    final url = Uri.parse(StoreApi.base)
        .replace(path: '/customer.html', fragment: challenge);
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
    if (r['user']['role'] != 'customer')
      throw Exception('Please use the staff dashboard.');
    if (!mounted) return;
    api.token = r['token'];
    if (persist) {
      try {
        await vault.write(key: 'session', value: api.token);
      } catch (_) {
        issue = 'Sign in again when you reopen the app.';
      }
    }
    if (!mounted) return;
    user = r['user'];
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
    if (tab == 2) await track();
  }

  Widget login() => ListView(
    children: [
      campaign(),
      title(signup ? 'Create your account' : 'Welcome back'),
      OutlinedButton.icon(
        onPressed: busy ? null : () => run(googleLogin),
        icon: const Icon(Icons.account_circle_outlined),
        label: const Text('Continue with Google'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(44, 50)),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: Text('or use your mobile number')),
      ),
      if (signup) field(name, 'Full name'),
      field(phone, 'Mobile number', numeric: true),
      field(password, 'Password · 8+ characters', secret: true),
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
        onPressed: () => setState(() => signup = !signup),
        child: Text(signup ? 'Already registered? Sign in' : 'Create account'),
      ),
    ],
  );
  Future<void> save(RowData p) => run(() async {
    final ids = List<String>.from(user['saved']);
    if (!ids.remove(p['_id'])) ids.add(p['_id']);
    user = await api.request('me', {'saved': ids}, 'PUT');
  });
  bool locationAsked = false;
  String locationHint = '';
  Future<void> locate() async {
    locationAsked = true;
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
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 15),
          ),
        );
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
        locationHint =
            'Check the PIN and add your house or flat number before ordering.';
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
            setState(() => locationHint = '');
            street.text = a['street'];
            pin.text = a['pin'];
          },
        ),
      field(name, 'Name'),
      field(street, 'House, street, landmark, city'),
      field(pin, 'PIN code', numeric: true),
      TextButton(
        onPressed: busy
            ? null
            : () => run(() async {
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
        if (cart.isEmpty) const Text('Choose a product to get started.'),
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
          Text('Products ${money(sum)}   ·   Delivery ${money(fee)}'),
          if (user.isEmpty)
            button('Sign in to checkout', () async {
              tab = 3;
            })
          else ...[
            address(),
            field(phone, 'Delivery mobile number', numeric: true),
            field(note, 'Delivery instructions (optional)'),
            Text("Pay ${money(sum + fee)} in cash when your order arrives."),
            button('Place COD order', () async {
              if (key.isEmpty)
                key =
                    '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
              final result = await api.request('orders', {
                'key': key,
                'fee': fee,
                'address': {
                  'name': name.text,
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
              orders = [result];
              tab = 2;
              note.clear();
              await track();
              await load();
            }),
          ],
        ],
      ],
    );
  }

  Future<void> track() async {
    final token = api.token;
    try {
      final rows = await api.request('orders');
      if (mounted && token == api.token)
        setState(() {
          orders = List<RowData>.from(rows);
          issue = '';
        });
    } catch (e) {
      if (mounted) setState(() => issue = message(e));
    }
  }

  Widget history() => RefreshIndicator(
    onRefresh: track,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        title('Your orders'),
        if (orders.isEmpty) const Text('No recent orders.'),
        for (final o in orders)
          Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(o['_id']),
                  title(o['status']),
                  Text("COD · ${money(o['total'])} · ${o['cash']}"),
                  for (final p in o['items'])
                    Text("${p['qty']} × ${p['name']} · ${p['variant']}"),
                  const Divider(),
                  for (final h in o['history'])
                    Text(
                      "✓  ${h['status']}   ${DateTime.fromMillisecondsSinceEpoch(h['at']).toString().substring(0, 16)}",
                    ),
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
            ),
          ),
      ],
    ),
  );
  Widget account() => ListView(
    children: [
      title(user['name']),
      Text(user['email'] ?? user['phone'] ?? ''),
      address(),
      if ((store['phone'] ?? '').isNotEmpty)
        button('Call store', () async {
          await launchUrl(Uri.parse("tel:${store['phone']}"));
        }),
      button('Sign out', () async {
        try {
          await api.request('logout', {});
        } finally {
          try {
            await vault.delete(key: 'session');
          } catch (_) {
            issue = 'Could not clear saved sign-in.';
          }
          alerts.stop();
          api.token = null;
          user = {};
          orders = [];
          cart.clear();
          key = '';
          savedOnly = false;
          locationAsked = false;
          locationHint = '';
          for (final c in [name, street, pin, note, phone, password]) {
            c.clear();
          }
          tab = 0;
        }
      }),
    ],
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      centerTitle: true,
      title: const Text(
        'COSMOS',
        style: TextStyle(
          fontFamily: 'serif',
          letterSpacing: 5,
          fontWeight: FontWeight.bold,
        ),
      ),
      actions: [
        IconButton(
          onPressed: () => tab == 2 && user.isNotEmpty ? track() : load(),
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
                    ? login()
                    : tab == 2
                    ? history()
                    : account(),
              ),
            ),
          ],
        ),
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (i) {
        if (busy) return;
        setState(() {
          tab = i;
          issue = '';
        });
        if (i == 2 && user.isNotEmpty) track();
      },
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
          label: 'Account',
        ),
      ],
    ),
  );
}
