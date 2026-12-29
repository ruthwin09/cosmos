import 'package:cosmos/main.dart' as shop;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class Fixture extends shop.StoreApi {
  @override
  Future<dynamic> request(
    String path, [
    shop.RowData? body,
    String? method,
  ]) async {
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

void main() {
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
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Velvet Lip Colour'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Velvet Lip Colour'));
      await tester.pumpAndSettle();
      expect(find.text('In stock · Cash on delivery'), findsOneWidget);
      expect(find.textContaining('5 available'), findsNothing);
      await tester.tap(find.text('Cherry'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Add to bag'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View bag'));
      await tester.pumpAndSettle();
      expect(find.text('Cherry'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
