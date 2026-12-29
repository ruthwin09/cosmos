import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmos/launch.dart';

void main() {
  for (final reduce in [false, true]) {
    testWidgets('Opening animation respects reduced motion: $reduce', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: const BoutiqueLaunch(child: Text('Shop')),
          ),
        ),
      );
      expect(find.text('Shop'), findsOneWidget);
      expect(find.text('COSMOS'), reduce ? findsNothing : findsOneWidget);
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump(const Duration(milliseconds: 650));
      expect(find.text('COSMOS'), findsNothing);
    });
  }
}
