import 'package:cosmos/rider.dart';
import 'package:cosmos/main.dart' as shop;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class Fixture extends shop.StoreApi {
  bool showOffer = false;
  @override
  Future<dynamic> request(
    String path, [
    shop.RowData? body,
    String? method,
  ]) async {
    if (path == 'auth/login')
      return {
        'token': 'test',
        'user': {
          'name': 'Anu',
          'role': 'customer',
          'phone': '9000000003',
          'addresses': [
            {'street': 'Market Road', 'pin': '577002'},
          ],
          'saved': [],
        },
      };
    if (path == 'orders?delivery=active')
      return [
        <String, dynamic>{
          '_id': 'COS-100',
          'status': 'On the way',
          'total': 25000,
          'items': [
            <String, dynamic>{
              'name': 'Velvet Lip Colour',
              'sku': 'Cherry',
              'variant': 'Cherry',
              'qty': 1,
            },
          ],
          'history': [
            {'status': 'Placed', 'at': 1000},
          ],
          'address': {'street': 'Market Road', 'pin': '577002'},
          'otp': '123456',
        },
      ];
    if (path == 'offers' && showOffer) return [
      <String,dynamic>{'_id':'combo:test','name':'Lip duo','regular':69800,
        'price':59900,'stock':1,'caption':'Two shades','variant':'Rosewood + Cherry',
        'image':'','products':[for(final shade in ['Rosewood','Cherry'])
          <String,dynamic>{'qty':1,'name':'Lip colour','variant':shade,'image':''}]}
    ];
    if (path == 'categories')
      return [
        {'category': 'Lips', 'label': 'Lips'},
      ];
    if (path == 'store') return {'open': true, 'minutes': 30, 'fee': 2500};
    return [
      for (final shade in ['Rosewood', 'Cherry'])
        <String, dynamic>{
          '_id': shade,
          'variant': shade,
          'name': 'Velvet Lip Colour',
          'brand': 'COSMOS',
          'stock': 5,
          'price': 34900,
          'category': 'Lips',
          'image': '',
        },
    ];
  }
}

class RiderFixture extends Fixture {
  String status = 'Assigned';
  @override
  Future<dynamic> request(
    String path, [
    shop.RowData? body,
    String? method,
  ]) async {
    if (path == 'auth/login')
      return {
        'token': 'staff',
        'user': {'name': 'Rider', 'role': 'driver'},
      };
    if (path == 'orders/COS-1') {
      status = body!['status'];
      return {};
    }
    if (path.startsWith('orders?'))
      return [
        <String, dynamic>{
          '_id': 'COS-1',
          'status': status,
          'total': 45000,
          'items': [],
          'cash': 'Pending',
          'address': {
            'street': 'Market Road',
            'pin': '577002',
            'phone': '9000000003',
            'name': 'Anu',
          },
        },
      ];
    return super.request(path, body, method);
  }
}

void main() {
  testWidgets('A customer can review and add a combo', (tester) async {
    await tester.pumpWidget(MaterialApp(home:shop.Shop(source: Fixture()..showOffer=true)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('View combo →'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View combo →'));
    await tester.pumpAndSettle();
    expect(find.text('1 × Lip colour'), findsNWidgets(2));
    await tester.tap(find.textContaining('Add combo ·'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Go to bag'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Server rider role opens assigned work instead of the shop', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final api = RiderFixture();
    await tester.pumpWidget(MaterialApp(home: shop.Shop(source: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Shop'), findsNothing);
    expect(find.text('Approx. address'), findsOneWidget);
    await tester.tap(find.textContaining('Start delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.status, 'On the way');
    expect(find.text('Verify delivery code'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Rider respects reduced motion and stops after delivery', (
    tester,
  ) async {
    Widget route(String stage, bool reduce) => MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: RiderRoute(status: stage),
        ),
      ),
    );
    await tester.pumpWidget(route('On the way', true));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(route('Arriving soon', false));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(route('Delivered', false));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('Profile opens delivery progress for the signed-in customer', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: shop.Shop(source: Fixture())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Anu'), findsOneWidget);
    expect(find.text('Default address'), findsOneWidget);
    await tester.tap(find.text('Track delivery'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(RiderRoute), findsOneWidget);
    expect(find.text('Velvet Lip Colour'), findsOneWidget);
    expect(find.text('My deliveries'), findsOneWidget);
    expect(find.textContaining('123456'), findsOneWidget);
    expect(find.text('On the way'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Campaign filters the collection and exposes price sorting', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: shop.Shop(source: Fixture())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shop now  →'));
    await tester.pumpAndSettle();
    expect(find.text('Shop now  →'), findsNothing);
    await tester.tap(find.byTooltip('Sort products'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Price: low to high'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Price ↑'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  for (final width in [320.0, 390.0, 760.0]) {
    testWidgets('Browse, choose a shade and view bag at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: shop.Shop(source: Fixture())));
      await tester.pumpAndSettle();
      expect(find.text('Lips'), findsWidgets);
      expect(find.text('Velvet Lip Colour'), findsOneWidget);
      expect(find.byType(Image), findsWidgets);
      expect(
        tester.getSize(find.byKey(const ValueKey('thumb-Rosewood'))).height,
        lessThanOrEqualTo(88),
      );
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Velvet Lip Colour'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Velvet Lip Colour'));
      await tester.pumpAndSettle();
      expect(find.text('In stock · COD or UPI'), findsOneWidget);
      expect(find.textContaining('5 available'), findsNothing);
      await tester.tap(find.text('Cherry'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Add to bag'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(find.textContaining('Go to bag'));
      await tester.pumpAndSettle();
      expect(find.text('Cherry'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
