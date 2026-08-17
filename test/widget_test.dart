import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_guard/app/kitchen_guard_app.dart';

void main() {
  testWidgets('registers a device with a manually entered key', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const KitchenGuardApp());

    expect(find.text('우리 집 주방을\n더 안전하게'), findsOneWidget);
    await tester.tap(find.byKey(const Key('start-device-setup-button')));
    await tester.pumpAndSettle();

    expect(find.text('기기를 등록해 주세요'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('device-key-field')),
      'KG-AB12-CD34',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('register-with-key-button')));
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('기기 등록이 완료됐어요'), findsOneWidget);
    await tester.tap(find.byKey(const Key('finish-device-setup-button')));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('현재 냄비 온도'), findsOneWidget);
  });

  testWidgets('registers a device from its QR code', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const KitchenGuardApp());
    await tester.tap(find.byKey(const Key('start-device-setup-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-qr-scanner-button')));
    await tester.pumpAndSettle();

    expect(find.text('QR 코드 스캔'), findsOneWidget);
    await tester.tap(find.byKey(const Key('scan-qr-code-button')));
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('기기 등록이 완료됐어요'), findsOneWidget);
  });

  testWidgets('shows the dashboard and navigates to history', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const KitchenGuardApp(initialSetupCompleted: true));

    expect(find.text('키친가드'), findsOneWidget);
    expect(find.text('현재 냄비 온도'), findsOneWidget);
    expect(find.text('우리 집 인덕션'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.history_outlined));
    await tester.pumpAndSettle();

    expect(find.text('조리 및 센서 기록을 확인하세요'), findsOneWidget);
    expect(find.text('최근 조리'), findsOneWidget);
    expect(find.text('시작'), findsWidgets);
    expect(find.text('종료'), findsWidgets);
  });

  testWidgets('shows pending and applied power command states', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const KitchenGuardApp(initialSetupCompleted: true));
    await tester.scrollUntilVisible(
      find.byKey(const Key('power-switch')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('power-switch')));
    await tester.pump();

    expect(find.text('인덕션 전원을 끌까요?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-power-off-button')));
    await tester.pump();

    expect(find.text('전원 끄는 중'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('전원이 꺼졌어요'), findsOneWidget);
  });

  testWidgets('finishes cooking while keeping induction power on', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const KitchenGuardApp(initialSetupCompleted: true));
    await tester.scrollUntilVisible(
      find.byKey(const Key('finish-cooking-button')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('finish-cooking-button')));
    await tester.pump();

    expect(find.text('조리 종료 중'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('조리가 종료됐어요'), findsOneWidget);
    final powerSwitch = tester.widget<Switch>(
      find.byKey(const Key('power-switch')),
    );
    expect(powerSwitch.value, isTrue);
  });

  testWidgets('sets a custom cooking timer by the minute', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const KitchenGuardApp(initialSetupCompleted: true));
    await tester.scrollUntilVisible(
      find.byKey(const Key('start-timer-button')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('start-timer-button'))),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-timer-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('cooking-timer-dial')), findsOneWidget);
    expect(find.text('30분'), findsOneWidget);
    await tester.tap(find.byKey(const Key('timer-minute-plus')));
    await tester.pump();
    expect(find.text('31분'), findsOneWidget);

    await tester.tap(find.byKey(const Key('apply-cooking-timer')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('timer-remaining-label')), findsOneWidget);
  });
}
