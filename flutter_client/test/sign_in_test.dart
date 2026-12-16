import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yinliu_flutter/main.dart';
import 'package:yinliu_flutter/subsonic.dart';

void main() {
  testWidgets('Invalid login can be corrected and retried', (tester) async {
    final attempts = <ServerLogin>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SignIn(
          connect: (login) async {
            attempts.add(login);
            throw const ServerError('账号验证失败，请检查用户名和密码');
          },
        ),
      ),
    );
    final address = find.byKey(const Key('server-address'));
    final submit = find.text('连接服务器');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('请输入以 HTTP 或 HTTPS 开头的服务器地址'), findsOneWidget);
    expect(attempts, isEmpty);

    await tester.enterText(address, 'https://music.example.com/navidrome/');
    await tester.enterText(find.byKey(const Key('server-user')), 'demo');
    await tester.enterText(find.byKey(const Key('server-password')), 'secret');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('账号验证失败，请检查用户名和密码'), findsOneWidget);
    expect(
      attempts.single.base.toString(),
      'https://music.example.com/navidrome',
    );
  });
}
