import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/app.dart';
import 'package:tafreegh/core/strings.dart';

void main() {
  testWidgets('التطبيق يعمل من اليمين لليسار', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: TafreeghApp()));
    expect(find.text(AppStrings.homePlaceholder), findsOneWidget);
    final dir = Directionality.of(
      tester.element(find.text(AppStrings.homePlaceholder)),
    );
    expect(dir, TextDirection.rtl);
  });
}
