import 'package:flutter_test/flutter_test.dart';
import 'package:geo_walk/main.dart';

void main() {
  testWidgets('アプリが起動して仮の画面が表示される', (tester) async {
    await tester.pumpWidget(const GeoWalkApp());

    expect(find.text('geo-walk'), findsOneWidget);
  });
}
