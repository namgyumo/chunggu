import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_guard/app/kitchen_guard_app.dart';

void main() {
  testWidgets('shows the dashboard and navigates to history', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const KitchenGuardApp());

    expect(find.text('키친가드'), findsOneWidget);
    expect(find.text('현재 냄비 온도'), findsOneWidget);
    expect(find.text('우리 집 인덕션'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.history_outlined));
    await tester.pumpAndSettle();

    expect(find.text('조리 및 센서 기록을 확인하세요'), findsOneWidget);
    expect(find.text('최근 조리'), findsOneWidget);
  });

  testWidgets('shows pending and applied power command states', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const KitchenGuardApp());
    await tester.scrollUntilVisible(
      find.byKey(const Key('power-switch')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('power-switch')));
    await tester.pump();

    expect(find.text('전원 끄는 중'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('전원이 꺼졌어요'), findsOneWidget);
  });
}
