import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:hd_status/app.dart';
import 'package:hd_status/services/backend.dart';

void main() {
  setUp(() {
    HdBackend.offlineForTests = true;
    // No gallery in widget tests: answer the permission request as denied so
    // Home shows its "Browse files" card.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.fluttercandies/photo_manager'),
      (call) async => call.method == 'requestPermissionExtend' ? PermissionState.denied.index : null,
    );
  });

  testWidgets('shows Welcome on first launch, then Home after Skip', (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const HdStatusApp());
    await tester.pumpAndSettle();

    expect(find.text('HD posts through your own WhatsApp chat'), findsOneWidget);
    expect(find.text('Ready for your next Status?'), findsNothing);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.text('Ready for your next Status?'), findsOneWidget);
    expect(find.text('HD posts through your own WhatsApp chat'), findsNothing);
  });

  testWidgets('goes straight to Home when Welcome was already seen', (tester) async {
    SharedPreferences.setMockInitialValues({'welcome_seen': true});

    await tester.pumpWidget(const HdStatusApp());
    await tester.pumpAndSettle();

    expect(find.text('Ready for your next Status?'), findsOneWidget);
    expect(find.text('HD posts through your own WhatsApp chat'), findsNothing);
  });
}
