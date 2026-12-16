# 墨音 Android 客户端

使用 Flutter 3.50.3、JDK 17 和 Android SDK 36。在 `flutter_client` 目录执行以下命令。Windows 上如果原生依赖遇到路径编码问题，可在纯英文路径下构建。

```powershell
flutter pub get
flutter analyze
flutter test test
flutter build apk --debug --target-platform android-arm64
```

调试包位于 `build/app/outputs/flutter-apk/app-debug.apk`。启动应用后填写设备可访问的服务器地址和账号。

## USB 联调

在 `flutter_client` 目录用 Node.js 启动演示服务器。

```powershell
$env:YINLIU_MOCK_HOST = '127.0.0.1'
node ../tools/mock-server.js 4533
```

在另一个终端执行 `adb reverse tcp:4533 tcp:4533`。客户端使用 `http://127.0.0.1:4533` 和演示账号 `demo` / `yinliu123`。从 `flutter_client` 目录执行 `flutter test integration_test/playback_test.dart -d <设备编号>` 可运行真机集成测试。
