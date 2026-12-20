import 'package:flutter_test/flutter_test.dart';
import 'package:spawnwalk/main.dart';

void main() {
  testWidgets('アプリが起動して仮の画面が表示される', (tester) async {
    await tester.pumpWidget(const SpawnwalkApp());

    expect(find.text('spawnwalk'), findsOneWidget);
  });
}
