import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yinliu_flutter/main.dart' as app;
import 'package:yinliu_flutter/subsonic.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> waitFor(WidgetTester tester, Finder target) async {
    for (var attempt = 0; attempt < 145; attempt++) {
      await tester.pump(const Duration(milliseconds: 200));
      if (target.evaluate().isNotEmpty) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final status = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data)
        .whereType<String>()
        .where(
          (text) =>
              text.contains('连接') ||
              text.contains('账号') ||
              text.contains('失败') ||
              text.contains('曲库'),
        );
    expect(
      target,
      findsWidgets,
      reason: 'Visible status: ${status.join(' / ')}',
    );
  }

  testWidgets('Sign in, search the catalog, and stream a track', (
    tester,
  ) async {
    const address = String.fromEnvironment(
      'YINLIU_TEST_SERVER',
      defaultValue: 'http://127.0.0.1:4533',
    );
    const demoPassword = 'yinliu123';
    final server = Subsonic(ServerLogin(address, 'demo', demoPassword));
    try {
      expect((await server.request('ping'))['status'], 'ok');
    } finally {
      server.close();
    }
    await app.launch(loginKey: 'integration_test_server_login');
    final signIn = find.text('连接服务器');
    final exitAccount = find.byTooltip('退出服务器');
    final initialPage = find.byWidgetPredicate(
      (widget) => widget is app.Library || widget is app.SignIn,
    );
    await waitFor(tester, initialPage);
    if (exitAccount.evaluate().isNotEmpty) {
      await tester.tap(exitAccount);
      await waitFor(tester, find.text('退出').hitTestable());
      await tester.tap(find.text('退出'));
    }
    await waitFor(tester, signIn);
    await tester.enterText(find.byKey(const Key('server-address')), address);
    await tester.enterText(find.byKey(const Key('server-user')), 'demo');
    final password = find.byKey(const Key('server-password'));
    await tester.enterText(password, 'incorrect');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await waitFor(tester, find.text('账号验证失败，请检查用户名和密码'));
    await tester.pumpAndSettle();
    tester.widget<TextField>(password).controller!.text = demoPassword;
    await tester.ensureVisible(signIn);
    await tester.pumpAndSettle();
    await tester.tap(signIn);
    await waitFor(tester, find.text('潮汐来信'));
    await tester.tap(find.byTooltip('播放音质'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('MP3 96 kbps'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('搜索'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '北岸电台');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await waitFor(tester, find.widgetWithText(ChoiceChip, '歌手'));
    await tester.tap(find.widgetWithText(ChoiceChip, '歌手'));
    await waitFor(tester, find.widgetWithText(ListTile, '北岸电台'));
    await tester.tap(find.widgetWithText(ChoiceChip, '全部'));
    await tester.enterText(find.byType(TextField), '海风经过站台');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    final track = find.ancestor(
      of: find.text('海风经过站台'),
      matching: find.byType(ListTile),
    );
    await waitFor(tester, track);
    await tester.ensureVisible(track.first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(tester.getTopLeft(track.first) + const Offset(28, 30));
    await waitFor(tester, find.text('正在播放'));
    final playerScreen = find.byType(app.PlayerScreen);
    final transport = tester.widget<app.PlayerScreen>(playerScreen).playback;
    await waitFor(tester, find.byTooltip('暂停').hitTestable());
    for (
      var attempt = 0;
      attempt < 36 && transport.position < const Duration(seconds: 1);
      attempt++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(
      transport.position,
      greaterThanOrEqualTo(const Duration(seconds: 1)),
    );
    await tester.ensureVisible(find.byTooltip('开启随机播放'));
    await tester.tap(find.byTooltip('开启随机播放'));
    await waitFor(tester, find.byTooltip('关闭随机播放'));
    final repeat = find.byTooltip('顺序播放，切换为列表循环');
    await tester.ensureVisible(repeat);
    await tester.tap(repeat);
    await waitFor(tester, find.byTooltip('列表循环，切换为单曲循环'));
    await tester.tap(find.byTooltip('暂停').hitTestable());
    await waitFor(tester, find.byTooltip('播放'));
    await tester.tap(find.byTooltip('歌词'));
    final lyricsLine = find.text('窗外的光慢慢落下');
    await waitFor(tester, lyricsLine);
    await tester.ensureVisible(lyricsLine);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(lyricsLine);
    final activeLyricsLine = find.ancestor(
      of: lyricsLine,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.selected == true,
      ),
    );
    await waitFor(tester, activeLyricsLine);
    expect(transport.position.inMilliseconds, closeTo(5000, 250));
    await tester.tap(find.byTooltip('添加到歌单'));
    await waitFor(tester, find.text('新建歌单并添加').hitTestable());
    await tester.tap(find.text('新建歌单并添加'));
    await waitFor(tester, find.byType(TextFormField).hitTestable());
    final playlistName = '联调歌单 ${DateTime.now().millisecondsSinceEpoch}';
    await tester.enterText(
      find.byType(TextFormField).hitTestable(),
      playlistName,
    );
    await tester.tap(find.widgetWithText(FilledButton, '新建'));
    await waitFor(tester, find.text('已添加到歌单'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, '曲库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('歌单'));
    final playlist = find.widgetWithText(ListTile, playlistName);
    await waitFor(tester, playlist);
    await tester.tap(playlist);
    await waitFor(tester, track);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('退出服务器'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('退出'));
    await waitFor(tester, signIn);
  });
}
