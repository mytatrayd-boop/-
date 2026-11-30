import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tafreegh/core/strings.dart';
import 'package:tafreegh/features/history/application/history_providers.dart';
import 'package:tafreegh/features/history/data/history_db.dart';
import 'package:tafreegh/features/history/presentation/history_screen.dart';
import 'package:tafreegh/features/transcribe/domain/transcript_line.dart';
import 'package:tafreegh/features/transcribe/presentation/result_screen.dart';
import 'package:tafreegh/theme/app_theme.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late HistoryDb db;

  setUpAll(() => initializeDateFormatting('ar'));
  setUp(() => db = HistoryDb(NativeDatabase.memory()));

  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
    await db.save(
      videoId: 'a1111111111',
      url: 'u1',
      title: 'تفريغ قديم',
      isAuto: false,
      lines: const [TranscriptLine.normal('سطر قديم')],
      now: DateTime.utc(2026, 1, 1),
    );
    await db.save(
      videoId: 'b2222222222',
      url: 'u2',
      title: 'تفريغ جديد',
      isAuto: true,
      lines: const [
        TranscriptLine.normal('مقدمة'),
        TranscriptLine.ayah('الْحَمْدُ لِلَّهِ'),
      ],
      now: DateTime.utc(2026, 2, 1),
    );
  });

  Future<void> disposeTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [historyDbProvider.overrideWithValue(db)],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: buildTheme(Brightness.light),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: HistoryScreen(),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }

  testWidgets('حالة الفراغ', (tester) async {
    await pumpScreen(tester);
    expect(find.byKey(const Key('historyEmpty')), findsOneWidget);
    expect(find.text(AppStrings.historyEmptyTitle), findsOneWidget);
    expect(find.text(AppStrings.historyEmptyHint), findsOneWidget);
    await disposeTree(tester);
  });

  testWidgets('قائمة مرتبة بالأحدث', (tester) async {
    await seed(tester);
    await pumpScreen(tester);
    final newer = tester.getTopLeft(find.text('تفريغ جديد')).dy;
    final older = tester.getTopLeft(find.text('تفريغ قديم')).dy;
    expect(newer, lessThan(older));
    expect(find.text('سطر قديم'), findsOneWidget); // معاينة أول سطر
    await disposeTree(tester);
  });

  testWidgets('فتح عنصر يعرض شاشة النتيجة نفسها', (tester) async {
    await seed(tester);
    await pumpScreen(tester);
    await tester.tap(find.text('تفريغ جديد'));
    await tester.pumpAndSettle();
    expect(find.byType(ResultScreen), findsOneWidget);
    expect(find.byKey(const Key('ayahBlock')), findsOneWidget);
    expect(find.byKey(const Key('autoWarning')), findsOneWidget);
    await disposeTree(tester);
  });

  testWidgets('حذف مع تأكيد، والإلغاء لا يحذف', (tester) async {
    await seed(tester);
    await pumpScreen(tester);
    final items = (await tester.runAsync(db.readAll))!.items;
    final newest = items.first;

    await tester.tap(find.byKey(Key('historyDelete_${newest.id}')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.deleteConfirmTitle), findsOneWidget);
    await tester.tap(find.text(AppStrings.cancel));
    await tester.pumpAndSettle();
    expect(find.text('تفريغ جديد'), findsOneWidget);

    await tester.tap(find.byKey(Key('historyDelete_${newest.id}')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text(AppStrings.delete));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('تفريغ جديد'), findsNothing);
    expect(find.text('تفريغ قديم'), findsOneWidget);
    await disposeTree(tester);
  });
}
