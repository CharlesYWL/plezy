import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/danmaku/danmaku_settings.dart';
import 'package:plezy/danmaku/danmaku_sheet.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/overlay_sheet.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  testWidgets('block sheet toggles types and adds and removes words', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokensAnimated]),
        home: OverlaySheetHost(
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    unawaited(OverlaySheetController.of(context).show<void>(builder: (_) => const DanmakuSheet())),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('屏蔽设置'));
    await tester.pumpAndSettle();

    final settings = SettingsService.instance;
    await tester.tap(find.text('顶部固定弹幕'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('彩色弹幕'));
    await tester.pumpAndSettle();
    expect(settings.read(DanmakuPrefs.blockTop), isTrue);
    expect(settings.read(DanmakuPrefs.blockColored), isTrue);
    expect(settings.read(DanmakuPrefs.blockScroll), isFalse);
    expect(find.text('已屏蔽'), findsNWidgets(2));

    await tester.enterText(find.byType(TextField), ' 剧透 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(settings.read(DanmakuPrefs.blockedWords), ['剧透']);

    await tester.scrollUntilVisible(find.text('剧透'), 100, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('剧透'));
    await tester.pumpAndSettle();
    expect(settings.read(DanmakuPrefs.blockedWords), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
