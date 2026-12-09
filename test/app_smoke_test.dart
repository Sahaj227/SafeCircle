import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/main.dart' as app;

void main() {
  testWidgets('opens the SafeCircle home screen without Firebase', (
    tester,
  ) async {
    await app.main();
    await tester.pumpAndSettle();

    expect(find.text('SafeCircle'), findsOneWidget);
    expect(find.text('Development build'), findsOneWidget);
  });
}
