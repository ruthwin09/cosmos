import 'package:cosmos/timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Order times are grouped by Indian date across midnight', (
    tester,
  ) async {
    final first = DateTime.utc(2026, 12, 29, 17, 58).millisecondsSinceEpoch;
    final midnight = DateTime.utc(2026, 12, 29, 18, 30).millisecondsSinceEpoch;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrderTimeline([
            {'at': first, 'status': 'Placed'},
            {'at': first, 'status': 'Accepted'},
            {'at': midnight, 'status': 'Delivered'},
          ]),
        ),
      ),
    );
    expect(find.textContaining('29 Dec 2026'), findsOneWidget);
    expect(find.textContaining('30 Dec 2026'), findsOneWidget);
    expect(find.text('11:28 PM'), findsNWidgets(2));
    expect(find.text('12:00 AM'), findsOneWidget);
  });
}
