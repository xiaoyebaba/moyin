# 墨音 Android 客户端

使用 Flutter 3.50.3、JDK 17 和 Android SDK 36。在 `flutter_client` 目录执行以下命令。Windows 上如果原生依赖遇到路径编码问题，可在纯英文路径下构建。

```powershell
flutter pub get
flutter analyze
flutter test test
flutter build apk --debug --target-platform android-arm64
```

调试包位于 `build/app/outputs/flutter-apk/app-debug.apk`。启动应用后填写设备可访问的服务器地址和账号。

正式版使用独立签名。将 `MOYIN_SIGNING_PROPERTIES` 指向仓库外的 Java properties 文件，其中包含 `storeFile`、`storePassword`、`keyAlias` 和 `keyPassword`。`storeFile` 可填写相对该文件的密钥库文件名。设置后运行 `flutter build apk --release`，并用 `apksigner verify` 校验生成的 APK。

修改音乐文件标签后，先在 Navidrome 扫描曲库。墨音按服务器索引搜索歌曲、歌手和专辑，并在歌曲列表显示歌手和专辑标签。进入「曲库 → 歌单」可以新建歌单，在歌曲菜单或播放页可以把当前歌曲加入已有或新建的歌单。歌单保存到当前服务器账号。

播放页打开「歌词」，带时间戳的内嵌歌词会跟随播放滚动。可以导入 LRC / TXT 或手动搜索 LRCLIB。开启「自动匹配设置」后，打开缺少同步歌词的曲目时，墨音会向 LRCLIB 发送歌名和歌手，并依据匹配结果的专辑和时长筛选。手动选择的歌词优先，自动匹配结果缓存在本机。

曲库右上角的「播放音质」可切换原始音质和 MP3 96 kbps。设置在下次从曲库点播时生效，省流量模式由服务器转码。连续缓冲超时后，墨音会尝试从当前进度重连一次。

右上角「检查更新」可查询公开的 GitHub Releases，并下载随版本发布的 `Moyin.apk`。私有仓库需要从浏览器登录 GitHub 下载。Android 确认安装时会校验签名，覆盖更新需使用相同签名的 APK。

## USB 联调

在 `flutter_client` 目录用 Node.js 启动演示服务器。

```powershell
$env:YINLIU_MOCK_HOST = '127.0.0.1'
node ../tools/mock-server.js 4533
```

在另一个终端执行 `adb reverse tcp:4533 tcp:4533`。客户端使用 `http://127.0.0.1:4533` 和演示账号 `demo` / `yinliu123`。从 `flutter_client` 目录执行 `flutter test integration_test/playback_test.dart -d <设备编号>` 可运行真机集成测试。
