import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hot_downloader.dart';
import 'local_music.dart';
import 'lyrics.dart';
import 'lyric_sources.dart';
import 'lyrics_view.dart';
import 'liquid_glass.dart';
import 'playback.dart';
import 'subsonic.dart';
import 'updates.dart';

const mint = Color(0xff765fd2);
const background = Color(0xfff6f4fb);
const panel = Color(0xffffffff);
const appName = '墨音';
const _ice = Color(0xff62c4d5);
const _ink = Color(0xff2c293c);
const _mutedInk = Color(0xff777286);
const _surfaceEdge = Color(0xff87809b);

Future<void> openNotificationSettings(BuildContext context) async {
  try {
    await const MethodChannel('moyin/android')
        .invokeMethod<void>('openNotificationSettings');
  } on PlatformException {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法打开系统通知设置')));
    }
  } on MissingPluginException {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('当前平台不支持此设置')));
    }
  }
}

Future<void> main() => launch();

Future<void> launch({String loginKey = 'server_login'}) async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'cn.yinliu.yinliu_flutter.playback',
    androidNotificationChannelName: '$appName 播放',
    androidNotificationChannelDescription: '显示正在播放的歌曲和系统播放控制',
    androidNotificationIcon: 'drawable/ic_notification',
    notificationColor: mint,
    androidNotificationOngoing: true,
  );
  await (await AudioSession.instance).configure(
    const AudioSessionConfiguration.music(),
  );
  runApp(YinliuApp(loginKey: loginKey));
}

class YinliuApp extends StatefulWidget {
  const YinliuApp({super.key, required this.loginKey});
  final String loginKey;
  @override
  State<YinliuApp> createState() => _YinliuAppState();
}

class _YinliuAppState extends State<YinliuApp> {
  static const storage = FlutterSecureStorage();
  Subsonic? server;
  bool starting = true;

  @override
  void initState() {
    super.initState();
    unawaited(restore());
  }

  Future<void> restore() async {
    try {
      final saved = await storage.read(key: widget.loginKey);
      if (saved != null && mounted) {
        final data = jsonDecode(saved) as Json;
        server = Subsonic(
          ServerLogin(
            text(data, 'address'),
            text(data, 'username'),
            text(data, 'password'),
          ),
        );
      }
    } on Object {
      server = null;
    }
    if (mounted) setState(() => starting = false);
  }

  Future<void> connect(ServerLogin login) async {
    final candidate = Subsonic(login);
    try {
      await candidate.request('ping');
      await storage.write(
        key: widget.loginKey,
        value: jsonEncode(login.toJson()),
      );
      if (mounted) {
        setState(() => server = candidate);
      } else {
        candidate.close();
      }
    } on Object {
      candidate.close();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    await storage.delete(key: widget.loginKey);
    if (!mounted) return;
    server?.close();
    setState(() => server = null);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const LiquidGlassBackdrop(),
          child ?? const SizedBox.shrink(),
        ],
      ),
    ),
    theme: ThemeData(
      brightness: Brightness.light,
      scaffoldBackgroundColor: Colors.transparent,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: mint,
            brightness: Brightness.light,
          ).copyWith(
            primary: mint,
            secondary: _ice,
            surface: panel,
            onSurface: _ink,
            outline: _surfaceEdge.withValues(alpha: .25),
          ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        titleTextStyle: TextStyle(
          color: _ink,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -.45,
        ),
      ),
      dividerColor: _surfaceEdge.withValues(alpha: .14),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: mint,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          minimumSize: const Size(0, 50),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: panel.withValues(alpha: .52),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: _surfaceEdge.withValues(alpha: .16)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: _surfaceEdge.withValues(alpha: .16)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: mint, width: 1.4),
        ),
      ),
    ),
    home: starting
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : server == null
        ? SignIn(connect: connect)
        : Library(
            key: ObjectKey(server),
            server: server!,
            disconnect: disconnect,
          ),
  );
}

class SignIn extends StatefulWidget {
  const SignIn({super.key, required this.connect});
  final Future<void> Function(ServerLogin) connect;
  @override
  State<SignIn> createState() => _SignInState();
}

class _SignInState extends State<SignIn> {
  final address = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  bool working = false;
  String? error;

  Future<void> submit() async {
    if (working) return;
    FocusScope.of(context).unfocus();
    setState(() {
      working = true;
      error = null;
    });
    try {
      await widget.connect(
        ServerLogin(address.text, username.text, password.text),
      );
    } on ServerError catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } on Exception {
      if (mounted) setState(() => error = '无法保存登录信息，请重试');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  void dispose() {
    address.dispose();
    username.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(actions: const [UpdateButton()]),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Cover(null, '', size: 60, icon: Icons.graphic_eq),
              ),
              const SizedBox(height: 24),
              Text(
                '连接你的曲库',
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text('使用 Navidrome 或兼容 Subsonic 的自建音乐服务器。'),
              const SizedBox(height: 28),
              LiquidGlass(
                padding: const EdgeInsets.all(20),
                radius: 26,
                child: Column(
                  children: [
                    TextField(
                      key: const Key('server-address'),
                      controller: address,
                      enabled: !working,
                      autocorrect: false,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: '服务器地址',
                        hintText: 'https://music.example.com',
                        prefixIcon: Icon(Icons.dns_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('server-user'),
                      controller: username,
                      enabled: !working,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: '用户名',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('server-password'),
                      controller: password,
                      enabled: !working,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) => submit(),
                      decoration: const InputDecoration(
                        labelText: '密码',
                        prefixIcon: Icon(Icons.lock_outline),
                      ),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: working ? null : submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      child: Text(working ? '正在连接…' : '连接服务器'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class Cover extends StatefulWidget {
  const Cover(
    this.server,
    this.id, {
    super.key,
    required this.size,
    this.icon = Icons.album_outlined,
    this.localAlbumId,
  });
  final Subsonic? server;
  final String id;
  final double size;
  final IconData icon;
  final String? localAlbumId;

  @override
  State<Cover> createState() => _CoverState();
}

class _CoverState extends State<Cover> {
  Uri? url;
  Future<Uint8List?>? artwork;

  @override
  void initState() {
    super.initState();
    prepare();
  }

  @override
  void didUpdateWidget(Cover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.server != widget.server ||
        oldWidget.id != widget.id ||
        oldWidget.localAlbumId != widget.localAlbumId ||
        oldWidget.size != widget.size) {
      prepare();
    }
  }

  void prepare() {
    if (widget.localAlbumId != null) {
      url = null;
      artwork = LocalMusic.artwork(widget.localAlbumId!);
    } else {
      artwork = null;
      url = widget.id.isEmpty
          ? null
          : widget.server?.cover(widget.id, (widget.size * 2).round());
    }
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: panel,
      child: Center(
        child: Icon(widget.icon, color: mint, size: widget.size * .48),
      ),
    );
    return SizedBox.square(
      dimension: widget.size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.size > 100 ? 22 : 10),
        child: artwork != null
            ? FutureBuilder<Uint8List?>(
                future: artwork,
                builder: (context, snapshot) => snapshot.data == null
                    ? placeholder
                    : Image.memory(
                        snapshot.data!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => placeholder,
                      ),
              )
            : url == null
            ? placeholder
            : Image.network(
                url.toString(),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

String errorMessage(Object error) => switch (error) {
  ServerError(:final message) => message,
  HotDownloaderError(:final message) => message,
  _ => '操作失败，请稍后重试',
};

class LoadingView<T> extends StatelessWidget {
  const LoadingView({
    super.key,
    required this.future,
    required this.render,
    required this.retry,
  });
  final Future<T> future;
  final Widget Function(T) render;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(errorMessage(snapshot.error!)),
              TextButton(onPressed: retry, child: const Text('重试')),
            ],
          ),
        );
      }
      return render(snapshot.requireData);
    },
  );
}

class OnlineSearchFallback extends StatefulWidget {
  const OnlineSearchFallback({
    super.key,
    required this.query,
    required this.openTrack,
    required this.serverScope,
  });
  final String query;
  final Future<void> Function(String) openTrack;
  final String serverScope;

  @override
  State<OnlineSearchFallback> createState() => _OnlineSearchFallbackState();
}

class _OnlineSearchFallbackState extends State<OnlineSearchFallback> {
  static const storage = FlutterSecureStorage();
  String get storageKey => 'moyin_import_connection.${widget.serverScope}';
  static const platformNames = {
    'qqmusic': 'QQ 音乐',
    'netease': '网易云音乐',
    'kuwo': '酷我音乐',
    'kugou': '酷狗音乐',
  };

  final address = TextEditingController(text: 'https://import.moyin.us.ci');
  final token = TextEditingController();
  HotDownloaderClient? client;
  List<OnlineSong> songs = [];
  Timer? poll;
  ImportJob? job;
  int pollFailures = 0;
  bool selecting = false;
  bool loading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    unawaited(loadConnection());
  }

  Future<void> loadConnection() async {
    try {
      final saved = await storage.read(key: storageKey);
      if (saved == null || !mounted || client != null) return;
      final data = jsonDecode(saved) as Json;
      address.text = text(data, 'address');
      token.text = text(data, 'token');
      client = HotDownloaderClient(address.text, token.text);
      await searchOnline();
    } on Object {
      if (mounted) setState(() => error = '在线下载服务设置无法读取，请重新配置');
    }
  }

  Future<void> configureAndSearch() async {
    final form = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('连接墨音入库服务'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: address,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'HTTPS 服务地址'),
                validator: (value) {
                  try {
                    final temporary = HotDownloaderClient(value ?? '', 'check');
                    temporary.close();
                    return null;
                  } on HotDownloaderError catch (failure) {
                    return failure.message;
                  }
                },
              ),
              const SizedBox(height: 12),
              const Text('配置后，曲库未命中的搜索词会发送到服务器配置的在线曲源。'),
              const SizedBox(height: 12),
              TextFormField(
                controller: token,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: '服务令牌'),
                validator: (value) =>
                    (value ?? '').trim().length < 16 ? '请输入有效的服务令牌' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: const Text('连接并搜索'),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    try {
      final next = HotDownloaderClient(address.text.trim(), token.text.trim());
      await storage.write(
        key: storageKey,
        value: jsonEncode({
          'address': next.base.toString(),
          'token': token.text.trim(),
        }),
      );
      if (!mounted) {
        next.close();
        return;
      }
      poll?.cancel();
      client?.close();
      client = next;
      if (mounted) setState(() => error = null);
      await searchOnline();
    } on Object catch (failure) {
      if (mounted) setState(() => error = errorMessage(failure));
    }
  }

  Future<void> searchOnline() async {
    if (loading) return;
    final service = client;
    if (service == null) {
      await configureAndSearch();
      return;
    }
    setState(() {
      loading = true;
      error = null;
      songs = [];
      job = null;
    });
    poll?.cancel();
    pollFailures = 0;
    try {
      final result = await service.searchImport(widget.query);
      if (!mounted) return;
      setState(() {
        songs = objects(result['songs']).map(OnlineSong.new).toList();
        final current = result['job'];
        job = current is Json ? ImportJob(current) : null;
        if (job == null && songs.isEmpty) error = '没有找到可入库的在线版本';
      });
      schedulePoll();
    } on Object catch (failure) {
      if (mounted) setState(() => error = errorMessage(failure));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> download(OnlineSong song) async {
    final service = client;
    if (service == null || selecting) return;
    setState(() {
      selecting = true;
      error = null;
    });
    try {
      final useBackup = song.supportsBackupDownload
          ? await showModalBottomSheet<bool>(
              context: context,
              builder: (context) => SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(title: Text(song.title)),
                    ListTile(
                      leading: const Icon(Icons.download_outlined),
                      title: const Text('常规下载'),
                      onTap: () => Navigator.pop(context, false),
                    ),
                    ListTile(
                      leading: const Icon(Icons.alt_route),
                      title: const Text('备用下载'),
                      onTap: () => Navigator.pop(context, true),
                    ),
                  ],
                ),
              ),
            )
          : false;
      if (useBackup == null || !mounted || client != service) return;
      final created = await service.startImport(
        text(song.data, 'choice'),
        useBackup: useBackup,
      );
      if (!mounted) return;
      setState(() {
        job = created;
        songs = [];
      });
      pollFailures = 0;
      schedulePoll();
    } on Object catch (failure) {
      if (mounted) setState(() => error = errorMessage(failure));
    } finally {
      if (mounted) setState(() => selecting = false);
    }
  }

  void schedulePoll() {
    poll?.cancel();
    final service = client;
    final current = job;
    if (service == null || current == null || !current.pending) return;
    poll = Timer(const Duration(seconds: 3), () async {
      try {
        final latest = await service.importStatus(current.id);
        if (!mounted || client != service || job != current) return;
        pollFailures = 0;
        setState(() {
          job = latest;
          error = null;
        });
      } on Object catch (failure) {
        if (!mounted || client != service || job != current) return;
        if (++pollFailures >= 3) {
          setState(() => error = errorMessage(failure));
          return;
        }
      }
      schedulePoll();
    });
  }

  @override
  void dispose() {
    poll?.cancel();
    address.dispose();
    token.dispose();
    client?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '曲库未找到歌曲。用「歌名 - 歌手」搜索可自动匹配。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            IconButton(
              tooltip: '设置在线入库服务',
              onPressed: configureAndSearch,
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: loading || selecting ? null : searchOnline,
            icon: loading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.search),
            label: Text(loading ? '正在搜索' : '搜索在线曲源'),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(error!, style: const TextStyle(color: Colors.orange)),
          ),
        if (job case final current?)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(current.pending ? Icons.sync : Icons.library_music),
            title: Text(current.label),
            subtitle: current.message.isEmpty ? null : Text(current.message),
            trailing: current.state == 'ready' && current.trackId.isNotEmpty
                ? IconButton(
                    tooltip: '播放已入库歌曲',
                    icon: const Icon(Icons.play_arrow),
                    onPressed: () async {
                      try {
                        await widget.openTrack(current.trackId);
                      } on Object catch (failure) {
                        if (mounted) {
                          setState(() => error = errorMessage(failure));
                        }
                      }
                    },
                  )
                : null,
          ),
        for (final song in songs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.music_note),
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${song.artist} · ${song.album} · ${platformNames[song.platform] ?? song.platform}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: '下载到服务器曲库',
              onPressed: selecting ? null : () => download(song),
              icon: const Icon(Icons.download_outlined),
            ),
          ),
      ],
    ),
  );
}

class LocalMusicPage extends StatefulWidget {
  const LocalMusicPage({super.key, required this.play});

  final void Function(List<Song>, int) play;

  @override
  State<LocalMusicPage> createState() => _LocalMusicPageState();
}

class _LocalMusicPageState extends State<LocalMusicPage> {
  List<Song> songs = [];
  bool loading = true;
  bool hasPermission = false;
  String? error;
  String filter = '';

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  Future<void> refresh() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      hasPermission = await LocalMusic.requestAccess();
      if (!hasPermission) {
        songs = [];
      } else {
        songs = await LocalMusic.songs();
      }
    } on PlatformException {
      error = '无法读取本机音乐，请检查文件访问权限后重试';
    } on MissingPluginException {
      error = '当前平台不支持读取本机音乐';
    } on Exception {
      error = '扫描本机音乐失败，请重试';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyword = filter.trim().toLowerCase();
    final filtered = keyword.isEmpty
        ? songs
        : songs
              .where(
                (song) =>
                    song.title.toLowerCase().contains(keyword) ||
                    song.artist.toLowerCase().contains(keyword) ||
                    song.album.toLowerCase().contains(keyword),
              )
              .toList();

    return Column(
      children: [
        if (hasPermission && songs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                hintText: '搜索本机歌曲、歌手或专辑',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => filter = value),
            ),
          ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: refresh, child: const Text('重试')),
                    ],
                  ),
                )
              : !hasPermission
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.library_music_outlined, size: 56),
                      const SizedBox(height: 12),
                      const Text('允许读取本机音频后，可以扫描和播放手机中的歌曲。'),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: refresh,
                        child: const Text('请求音频权限'),
                      ),
                      TextButton(
                        onPressed: () =>
                            const MethodChannel('moyin/android')
                                .invokeMethod<void>('openApplicationSettings'),
                        child: const Text('打开应用权限设置'),
                      ),
                    ],
                  ),
                )
              : filtered.isEmpty
              ? Center(child: Text(songs.isEmpty ? '没有找到本机音乐' : '没有匹配的歌曲'))
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final song = filtered[index];
                    final details = [song.artist, song.album]
                        .where((value) => value.isNotEmpty && value != '未知专辑')
                        .join(' · ');
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      child: Material(
                        color: panel.withValues(alpha: .66),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(
                            color: _surfaceEdge.withValues(alpha: .14),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 3,
                          ),
                          leading: Cover(
                            null,
                            '',
                            size: 50,
                            localAlbumId: song.localAlbumId,
                          ),
                          title: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            details.isEmpty ? '未知歌手' : details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: mint.withValues(alpha: .13),
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(
                                color: mint.withValues(alpha: .17),
                              ),
                            ),
                            child: const Icon(Icons.play_arrow_rounded),
                          ),
                          onTap: () => widget.play(filtered, index),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class CollectionPage<T> extends StatefulWidget {
  const CollectionPage({
    super.key,
    required this.title,
    required this.load,
    required this.render,
    this.changes,
  });
  final String title;
  final Future<T> Function() load;
  final Widget Function(T) render;
  final Listenable? changes;
  @override
  State<CollectionPage<T>> createState() => _CollectionPageState<T>();
}

class _CollectionPageState<T> extends State<CollectionPage<T>> {
  late Future<T> data = widget.load();

  @override
  void initState() {
    super.initState();
    widget.changes?.addListener(refresh);
  }

  @override
  void dispose() {
    widget.changes?.removeListener(refresh);
    super.dispose();
  }

  void refresh() => setState(() => data = widget.load());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: LoadingView<T>(future: data, render: widget.render, retry: refresh),
  );
}

class Library extends StatefulWidget {
  const Library({super.key, required this.server, required this.disconnect});
  final Subsonic server;
  final Future<void> Function() disconnect;
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> {
  late final playback = Playback(server, SharedPreferencesAsync());
  late Future<List<Json>> collection;
  Future<List<Song>>? favorites;
  Future<Json>? results;
  String submittedQuery = '';
  final query = TextEditingController();
  final pendingStars = <String>{};
  final playlistChanges = ValueNotifier(0);
  bool editingPlaylist = false;
  String searchType = 'all';
  int page = 0;
  int category = 0;
  int albumOffset = 0;
  bool closing = false;
  Subsonic get server => widget.server;

  @override
  void initState() {
    super.initState();
    collection = server.albums();
    unawaited(playback.restore());
  }

  @override
  void dispose() {
    query.dispose();
    playlistChanges.dispose();
    playback.dispose();
    super.dispose();
  }

  void loadCollection() {
    collection = switch (category) {
      1 => server.artists(),
      2 => server.playlists(),
      _ => server.albums(offset: albumOffset),
    };
  }

  Future<List<Song>> loadFavorites() =>
      server.songs('getStarred2', 'starred2', 'song');

  void search() {
    final keyword = query.text.trim();
    FocusScope.of(context).unfocus();
    final next = keyword.isEmpty ? null : server.search(keyword);
    setState(() {
      submittedQuery = keyword;
      results = next;
    });
  }

  void showPlayer() => unawaited(
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          server: server,
          playback: playback,
          addToPlaylist: (song) => editPlaylist(song: song),
        ),
      ),
    ),
  );

  void play(List<Song> songs, int index) {
    if (playback.loading) return;
    unawaited(playback.playQueue(songs, index));
    showPlayer();
  }

  Future<void> toggleFavorite(Song song) async {
    if (!pendingStars.add(song.id)) return;
    try {
      final songs = await loadFavorites();
      final remove = songs.any((item) => item.id == song.id);
      await server.request(remove ? 'unstar' : 'star', {'id': song.id});
      if (!mounted) return;
      if (page == 2) refreshFavorites();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(remove ? '已取消收藏' : '已收藏')));
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    } finally {
      pendingStars.remove(song.id);
    }
  }

  void refreshFavorites() {
    final next = loadFavorites();
    setState(() {
      favorites = next;
    });
  }

  Future<String?> playlistName() {
    final form = GlobalKey<FormState>();
    var name = '';
    return showDialog<String>(
      context: context,
      builder: (context) {
        void submit() {
          if (form.currentState!.validate()) {
            Navigator.pop(context, name.trim());
          }
        }

        return AlertDialog(
          title: const Text('新建歌单'),
          content: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(labelText: '歌单名称'),
              onChanged: (value) => name = value,
              onFieldSubmitted: (_) => submit(),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? '请输入歌单名称' : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(onPressed: submit, child: const Text('新建')),
          ],
        );
      },
    );
  }

  Future<String?> selectPlaylist() {
    late var playlists = server.playlists();
    return showModalBottomSheet<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SizedBox(
            height: 320,
            child: Column(
              children: [
                const ListTile(title: Text('添加到歌单')),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('新建歌单并添加'),
                  onTap: () => Navigator.pop(context, ''),
                ),
                Expanded(
                  child: LoadingView<List<Json>>(
                    future: playlists,
                    retry: () => update(() => playlists = server.playlists()),
                    render: (items) {
                      final writable = items.where((item) {
                        final owner = text(item, 'owner');
                        return text(item, 'id').isNotEmpty &&
                            (owner.isEmpty || owner == server.login.username);
                      }).toList();
                      return writable.isEmpty
                          ? const Center(child: Text('暂无可编辑的歌单'))
                          : ListView.builder(
                              itemCount: writable.length,
                              itemBuilder: (_, index) {
                                final item = writable[index];
                                return ListTile(
                                  title: Text(text(item, 'name')),
                                  onTap: () =>
                                      Navigator.pop(context, text(item, 'id')),
                                );
                              },
                            );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> editPlaylist({Song? song}) async {
    if (editingPlaylist) return;
    editingPlaylist = true;
    try {
      final id = song == null ? '' : await selectPlaylist();
      if (id == null || !mounted) return;
      if (id.isEmpty) {
        final name = await playlistName();
        if (name == null || !mounted) return;
        await server.createPlaylist(name, songId: song?.id);
      } else if (song != null) {
        final entries = await server.playlistSongs(id);
        if (!mounted) return;
        if (entries.any((entry) => entry.id == song.id)) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('歌曲已在歌单中')));
          return;
        }
        await server.addToPlaylist(id, song.id);
      }
      if (!mounted) return;
      if (page == 0 && category == 2) setState(loadCollection);
      playlistChanges.value++;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(song == null ? '已新建歌单' : '已添加到歌单')),
      );
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    } finally {
      editingPlaylist = false;
    }
  }

  void openCollection(Json item, String type) {
    final id = text(item, 'id');
    final name = text(item, 'name');
    if (id.isEmpty) return;
    if (type == 'artist') {
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => CollectionPage<List<Json>>(
              title: name,
              load: () => server.artistAlbums(id),
              render: (items) => collections(items, 'album'),
            ),
          ),
        ),
      );
    } else {
      final playlist = type == 'playlist';
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => CollectionPage<List<Song>>(
              title: name,
              load: () => playlist
                  ? server.playlistSongs(id)
                  : server.songs('getAlbum', 'album', 'song', {'id': id}),
              changes: playlist ? playlistChanges : null,
              render: (songs) => playlist && songs.isEmpty
                  ? const Center(child: Text('可从歌曲菜单添加歌曲'))
                  : songList(songs),
            ),
          ),
        ),
      );
    }
  }

  Widget collectionTile(Json item, String type) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    child: Material(
      color: panel.withValues(alpha: .64),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: _surfaceEdge.withValues(alpha: .14)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
        leading: Cover(
          server,
          text(item, 'coverArt'),
          size: 50,
          icon: switch (type) {
            'artist' => Icons.person_outline,
            'playlist' => Icons.queue_music,
            _ => Icons.album_outlined,
          },
        ),
        title: Text(
          text(item, 'name'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: type == 'playlist'
            ? Text(
                '${text(item, 'songCount').isEmpty ? '0' : text(item, 'songCount')} 首歌曲',
              )
            : text(item, 'artist').isEmpty
            ? null
            : Text(text(item, 'artist')),
        trailing: Icon(
          Icons.arrow_outward_rounded,
          color: mint.withValues(alpha: .8),
        ),
        onTap: () => openCollection(item, type),
      ),
    ),
  );

  Widget collections(List<Json> items, String type) {
    if (items.isEmpty) return const Center(child: Text('暂无内容'));
    if (type != 'album') {
      return ListView.builder(
        itemCount: items.length,
        itemBuilder: (_, index) => collectionTile(items[index], type),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 12.0;
        const padding = 16.0;
        final columns = (constraints.maxWidth / 165).floor().clamp(2, 5);
        final width =
            (constraints.maxWidth - padding * 2 - spacing * (columns - 1)) /
            columns;
        final captionHeight = MediaQuery.textScalerOf(context).scale(52);
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(padding, 8, padding, 12),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            mainAxisExtent: width + captionHeight,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            final artist = text(item, 'artist');
            final album = text(item, 'name');
            final title = album.isEmpty || album == '[Unknown Album]'
                ? (artist.isEmpty ? '未知专辑' : artist)
                : album;
            return Material(
              color: panel.withValues(alpha: .78),
              borderRadius: BorderRadius.circular(22),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(color: _surfaceEdge.withValues(alpha: .16)),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => openCollection(item, type),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(5),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Cover(
                          server,
                          text(item, 'coverArt'),
                          size: width - 10,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(13, 4, 13, 9),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            if (artist.isNotEmpty && artist != title)
                              Text(
                                artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget songTile(List<Song> songs, int index) {
    final song = songs[index];
    final subtitle = [song.artist, song.album]
        .where((value) => value.trim().isNotEmpty && value != '[Unknown Album]')
        .join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Material(
        color: panel.withValues(alpha: .66),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: _surfaceEdge.withValues(alpha: .14)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 3,
          ),
          leading: Cover(
            server,
            song.cover,
            size: 50,
            localAlbumId: song.isLocal ? song.localAlbumId : null,
          ),
          title: Text(
            song.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: PopupMenuButton<String>(
            tooltip: '歌曲操作',
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (action) {
              if (action == 'playlist') {
                unawaited(editPlaylist(song: song));
              } else {
                unawaited(toggleFavorite(song));
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'playlist', child: Text('添加到歌单')),
              PopupMenuItem(value: 'favorite', child: Text('切换收藏')),
            ],
          ),
          onTap: () => play(songs, index),
        ),
      ),
    );
  }

  Widget songList(List<Song> songs) => songs.isEmpty
      ? const Center(child: Text('暂无歌曲'))
      : ListView.builder(
          itemCount: songs.length,
          itemBuilder: (_, index) => songTile(songs, index),
        );

  Widget categoryTab(int value, String label) {
    final selected = category == value;
    final radius = BorderRadius.circular(17);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          child: Material(
            color: Colors.transparent,
            borderRadius: radius,
            child: InkWell(
              borderRadius: radius,
              onTap: () {
                if (selected) return;
                setState(() {
                  category = value;
                  loadCollection();
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  gradient: selected
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            mint.withValues(alpha: .31),
                            _ice.withValues(alpha: .12),
                          ],
                        )
                      : null,
                  borderRadius: radius,
                  border: Border.all(
                    color: selected
                        ? _surfaceEdge.withValues(alpha: .24)
                        : Colors.transparent,
                  ),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: mint.withValues(alpha: .13),
                            blurRadius: 14,
                            spreadRadius: -6,
                          ),
                        ]
                      : const [],
                ),
                child: Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: selected ? _ink : _mutedInk,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget libraryBody() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: LiquidGlass(
          radius: 20,
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              categoryTab(0, '专辑'),
              categoryTab(1, '歌手'),
              categoryTab(2, '歌单'),
            ],
          ),
        ),
      ),
      if (category == 2)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.playlist_add),
                label: const Text('新建歌单'),
                onPressed: editPlaylist,
              ),
              IconButton(
                tooltip: '刷新歌单',
                icon: const Icon(Icons.refresh),
                onPressed: () => setState(loadCollection),
              ),
            ],
          ),
        ),
      Expanded(
        child: LoadingView<List<Json>>(
          future: collection,
          retry: () => setState(loadCollection),
          render: (items) => Column(
            children: [
              Expanded(
                child: collections(items, switch (category) {
                  1 => 'artist',
                  2 => 'playlist',
                  _ => 'album',
                }),
              ),
              if (category == 0 && (albumOffset > 0 || items.length == 40))
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      onPressed: albumOffset == 0
                          ? null
                          : () => setState(() {
                              albumOffset -= 40;
                              loadCollection();
                            }),
                      child: const Text('上一页'),
                    ),
                    Text('第 ${albumOffset ~/ 40 + 1} 页'),
                    TextButton(
                      onPressed: items.length < 40
                          ? null
                          : () => setState(() {
                              albumOffset += 40;
                              loadCollection();
                            }),
                      child: const Text('下一页'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget searchBody() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: LiquidGlass(
          radius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            controller: query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => search(),
            decoration: InputDecoration(
              filled: false,
              labelText: '搜索歌曲、专辑或歌手',
              suffixIcon: IconButton(
                tooltip: '搜索',
                icon: const Icon(Icons.search),
                onPressed: search,
              ),
            ),
          ),
        ),
      ),
      if (results != null)
        Wrap(
          spacing: 8,
          children: [
            for (final (type, label) in const [
              ('all', '全部'),
              ('song', '歌曲'),
              ('album', '专辑'),
              ('artist', '歌手'),
            ])
              ChoiceChip(
                showCheckmark: false,
                label: Text(label),
                selected: searchType == type,
                selectedColor: mint.withValues(alpha: .22),
                side: BorderSide(
                  color: searchType == type
                      ? mint.withValues(alpha: .54)
                      : _surfaceEdge.withValues(alpha: .19),
                ),
                labelStyle: TextStyle(
                  color: searchType == type ? _ink : _mutedInk,
                  fontWeight: searchType == type
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
                onSelected: (_) => setState(() => searchType = type),
              ),
          ],
        ),
      Expanded(
        child: results == null
            ? const Center(child: Text('输入关键词搜索曲库'))
            : LoadingView<Json>(
                future: results!,
                retry: search,
                render: (data) {
                  List<Json> group(String type) =>
                      searchType == 'all' || searchType == type
                      ? objects(data[type])
                      : [];
                  final songs = group('song')
                      .map(Song.new)
                      .where((song) => song.id.isNotEmpty)
                      .toList();
                  final albums = group('album');
                  final artists = group('artist');
                  return ListView(
                    children: [
                      if (songs.isEmpty)
                        if (albums.isEmpty && artists.isEmpty)
                          const ListTile(title: Text('曲库中没有匹配结果')),
                      if (objects(data['song']).isEmpty &&
                          objects(data['album']).isEmpty &&
                          objects(data['artist']).isEmpty &&
                          (searchType == 'all' || searchType == 'song'))
                        OnlineSearchFallback(
                          key: ValueKey(submittedQuery),
                          query: submittedQuery,
                          serverScope: server.login.base.toString(),
                          openTrack: (id) async {
                            final result = await server.request('getSong', {
                              'id': id,
                            });
                            final item = result['song'];
                            if (item is! Json || Song(item).id.isEmpty) {
                              throw const ServerError('曲库还未返回这首歌');
                            }
                            if (mounted) play([Song(item)], 0);
                          },
                        ),
                      if (searchType == 'all' && songs.isNotEmpty)
                        const ListTile(title: Text('歌曲')),
                      for (var index = 0; index < songs.length; index++)
                        songTile(songs, index),
                      if (searchType == 'all' && albums.isNotEmpty)
                        const ListTile(title: Text('专辑')),
                      for (final album in albums)
                        collectionTile(album, 'album'),
                      if (searchType == 'all' && artists.isNotEmpty)
                        const ListTile(title: Text('歌手')),
                      for (final artist in artists)
                        collectionTile(artist, 'artist'),
                    ],
                  );
                },
              ),
      ),
    ],
  );

  Future<void> logout() async {
    if (closing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出当前服务器？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || closing) return;
    setState(() => closing = true);
    try {
      await widget.disconnect();
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('退出失败，请重试')));
      }
    } finally {
      if (mounted) setState(() => closing = false);
    }
  }

  Future<void> chooseStreamingQuality() async {
    try {
      final current = await playback.saveData;
      if (!mounted) return;
      final selected = await showDialog<bool>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('播放音质'),
          children: [
            for (final (value, label) in const [
              (false, '原始音质'),
              (true, '省流量 · MP3 96 kbps'),
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, value),
                child: Text(current == value ? '$label ✓' : label),
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Text('下次从曲库点播时生效。省流量模式需要服务器支持转码。'),
            ),
          ],
        ),
      );
      if (selected != null && mounted) await playback.setSaveData(selected);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法保存播放音质，请重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        page == 3 ? '本机音乐' : [appName, '搜索', '收藏'][page],
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      actions: [
        if (Platform.isAndroid)
          LiquidGlassButton(
            tooltip: '通知栏与锁屏设置',
            icon: const Icon(Icons.notifications_active_outlined),
            onPressed: () => openNotificationSettings(context),
          ),
        if (page != 3)
          LiquidGlassButton(
            tooltip: '播放音质',
            icon: const Icon(Icons.tune),
            onPressed: chooseStreamingQuality,
          ),
        const UpdateButton(),
        LiquidGlassButton(
          tooltip: '退出服务器',
          icon: const Icon(Icons.logout_outlined),
          onPressed: closing ? null : logout,
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: switch (page) {
        1 => searchBody(),
        2 => LoadingView<List<Song>>(
          future: favorites ??= loadFavorites(),
          render: songList,
          retry: refreshFavorites,
        ),
        3 => LocalMusicPage(play: play),
        _ => libraryBody(),
      },
    ),
    bottomNavigationBar: Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: LiquidGlass(
        radius: 28,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListenableBuilder(
              listenable: playback,
              builder: (context, _) {
                final song = playback.current;
                if (song == null) return const SizedBox.shrink();
                return ListTile(
                  leading: Cover(
                    server,
                    song.cover,
                    size: 42,
                    localAlbumId: song.isLocal ? song.localAlbumId : null,
                  ),
                  title: Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: PlayButton(playback),
                  onTap: showPlayer,
                );
              },
            ),
            _GlassNavigationBar(
              selectedIndex: page,
              onDestinationSelected: (target) => setState(() {
                page = target;
                if (target == 0 && category == 2) loadCollection();
                if (target == 2) favorites = loadFavorites();
              }),
            ),
          ],
        ),
      ),
    ),
  );
}

class _GlassNavigationBar extends StatelessWidget {
  const _GlassNavigationBar({
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  static const destinations = [
    (Icons.library_music_outlined, '曲库'),
    (Icons.search_rounded, '搜索'),
    (Icons.favorite_border_rounded, '收藏'),
    (Icons.phone_android_outlined, '本机'),
  ];

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 76,
    child: Row(
      children: [
        for (var index = 0; index < destinations.length; index++)
          Expanded(
            child: _item(index, destinations[index].$1, destinations[index].$2),
          ),
      ],
    ),
  );

  Widget _item(int index, IconData icon, String label) {
    final selected = selectedIndex == index;
    final radius = BorderRadius.circular(20);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: () => onDestinationSelected(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    width: selected ? 58 : 44,
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: selected
                          ? LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                mint.withValues(alpha: .31),
                                _ice.withValues(alpha: .13),
                              ],
                            )
                          : null,
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: selected
                            ? _surfaceEdge.withValues(alpha: .24)
                            : Colors.transparent,
                      ),
                      boxShadow: selected
                          ? [
                              BoxShadow(
                                color: mint.withValues(alpha: .12),
                                blurRadius: 15,
                                spreadRadius: -7,
                              ),
                            ]
                          : const [],
                    ),
                    child: Icon(
                      icon,
                      size: 22,
                      color: selected ? _ink : _mutedInk,
                    ),
                  ),
                  const SizedBox(height: 4),
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 180),
                    style: TextStyle(
                      color: selected ? _ink : _mutedInk,
                      fontSize: 11,
                      height: 1.1,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                    child: Text(label),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PlayButton extends StatelessWidget {
  const PlayButton(this.playback, {super.key, this.large = false});
  final Playback playback;
  final bool large;

  @override
  Widget build(BuildContext context) => StreamBuilder<PlayerState>(
    stream: playback.player.playerStateStream,
    builder: (context, snapshot) {
      final state = snapshot.data ?? playback.player.playerState;
      final playing =
          state.playing && state.processingState != ProcessingState.completed;
      final loading = playback.loading;
      final icon = loading
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(playing ? Icons.pause : Icons.play_arrow);
      final label = loading
          ? '正在连接音频'
          : playback.error != null
          ? '重试播放'
          : playing
          ? '暂停'
          : '播放';
      return LiquidGlassButton(
        tooltip: label,
        icon: icon,
        onPressed: loading ? null : playback.toggle,
        size: large ? 76 : 48,
        prominent: large,
      );
    },
  );
}

String durationLabel(Duration time) =>
    '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.server,
    required this.playback,
    required this.addToPlaylist,
  });
  final Subsonic server;
  final Playback playback;
  final Future<void> Function(Song) addToPlaylist;
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with SingleTickerProviderStateMixin {
  static const autoLyricsKey = 'lyrics.autoOnline';
  double? seekValue;
  bool showLyrics = false;
  final lyricRequests = <String, Future<Lyrics>>{};
  final lyricPreferences = SharedPreferencesAsync();
  bool choosingLyrics = false;
  Playback get playback => widget.playback;
  late final AnimationController disc;
  late final StreamSubscription<PlayerState> discSubscription;

  @override
  void initState() {
    super.initState();
    disc = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    discSubscription = playback.player.playerStateStream.listen((state) {
      if (state.playing) {
        if (!disc.isAnimating) disc.repeat();
      } else {
        disc.stop();
      }
    });
  }

  String lyricKey(Song song) =>
      'lyrics.${jsonEncode([widget.server.login.base.toString(), widget.server.login.username, song.id])}';

  Future<Lyrics> loadLyrics(Song song) async {
    final key = lyricKey(song);
    final saved = Lyrics.fromText(await lyricPreferences.getString(key) ?? '');
    if (saved.lines.isNotEmpty) return saved;
    final embedded = song.isLocal
        ? const Lyrics([])
        : await widget.server.lyrics(song);
    if (embedded.synced ||
        !mounted ||
        await lyricPreferences.getBool(autoLyricsKey) != true) {
      return embedded;
    }
    final cacheKey = 'online.$key';
    final cached = Lyrics.fromText(
      await lyricPreferences.getString(cacheKey) ?? '',
    );
    final timedOnly = embedded.lines.isNotEmpty;
    if (cached.synced || (!timedOnly && cached.lines.isNotEmpty)) return cached;
    if (!mounted) return embedded;
    try {
      final raw = await findOnlineLyrics(song, timedOnly: timedOnly);
      if (raw == null) return embedded;
      await lyricPreferences.setString(cacheKey, raw);
      return Lyrics.fromText(raw);
    } on Exception {
      if (timedOnly) return embedded;
      throw const ServerError('自动在线匹配歌词失败，可重试或选择歌词来源');
    }
  }

  Future<void> configureAutoLyrics() async {
    try {
      final enabled = await lyricPreferences.getBool(autoLyricsKey) ?? false;
      if (!mounted) return;
      final change = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('自动在线匹配歌词'),
          content: Text(
            '${enabled ? '当前已开启。' : '当前已关闭。'}打开歌词页时，若服务器没有带时间戳的歌词，墨音会把歌名和歌手发送给 LRCLIB 进行匹配。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, !enabled),
              child: Text(enabled ? '关闭自动匹配' : '开启自动匹配'),
            ),
          ],
        ),
      );
      if (change == null || !mounted) return;
      await lyricPreferences.setBool(autoLyricsKey, change);
      if (mounted) setState(lyricRequests.clear);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法保存歌词设置，请重试')));
      }
    }
  }

  Future<void> changeLyrics(Song song) async {
    if (choosingLyrics) return;
    setState(() => choosingLyrics = true);
    try {
      final raw = await chooseLyrics(context, song);
      if (raw == null || !mounted) return;
      final lyrics = Lyrics.fromText(raw);
      if (lyrics.lines.isEmpty) throw const FormatException('Empty lyrics');
      await lyricPreferences.setString(lyricKey(song), raw);
      if (mounted) {
        setState(() {
          lyricRequests[song.id] = Future.value(lyrics);
        });
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('无法导入歌词，请选择 UTF-8 或带 BOM 的 UTF-16 LRC / TXT 文件。'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => choosingLyrics = false);
    }
  }

  Widget lyricPanel(Song song) => Column(
    children: [
      Expanded(
        child: LoadingView<Lyrics>(
          key: ValueKey(song.id),
          future: lyricRequests.putIfAbsent(song.id, () => loadLyrics(song)),
          retry: () => setState(() {
            lyricRequests[song.id] = loadLyrics(song);
          }),
          render: (lyrics) => lyrics.lines.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      '暂无可用歌词，可以导入文件或在线搜索。',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : LyricsView(
                  key: ObjectKey(lyrics),
                  lyrics: lyrics,
                  playback: playback,
                ),
        ),
      ),
      Wrap(
        alignment: WrapAlignment.center,
        children: [
          TextButton(
            onPressed: choosingLyrics ? null : () => changeLyrics(song),
            child: const Text('选择歌词来源'),
          ),
          TextButton(
            onPressed: configureAutoLyrics,
            child: const Text('自动匹配设置'),
          ),
        ],
      ),
    ],
  );

  Widget discPlayer(Song song, double size) => RotationTransition(
    turns: disc,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: [Color(0xff43365f), panel, background],
          stops: [0.2, 0.68, 1],
        ),
        boxShadow: [
          BoxShadow(color: mint.withValues(alpha: 0.16), blurRadius: 36),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipOval(
            child: Cover(
              widget.server,
              song.cover,
              size: size * 0.74,
              localAlbumId: song.isLocal ? song.localAlbumId : null,
            ),
          ),
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24, width: 2),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  void dispose() {
    unawaited(discSubscription.cancel());
    disc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('正在播放'),
      actions: [
        ListenableBuilder(
          listenable: playback,
          builder: (context, _) {
            final song = playback.current;
            if (song == null || song.isLocal) return const SizedBox.shrink();
            return LiquidGlassButton(
              tooltip: '添加到歌单',
              icon: const Icon(Icons.playlist_add),
              onPressed: () => widget.addToPlaylist(song),
            );
          },
        ),
        LiquidGlassButton(
          tooltip: showLyrics ? '显示封面' : '歌词',
          icon: const Icon(Icons.lyrics_outlined),
          selectedIcon: const Icon(Icons.album_outlined),
          selected: showLyrics,
          onPressed: () => setState(() => showLyrics = !showLyrics),
        ),
      ],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: playback,
        builder: (context, _) {
          final song = playback.current;
          if (song == null) return const Center(child: Text('暂无歌曲'));
          return Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: showLyrics
                      ? LiquidGlass(
                          radius: 20,
                          blur: 18,
                          child: lyricPanel(song),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.biggest.shortestSide
                                .clamp(0.0, 380.0);
                            return Center(child: discPlayer(song, width));
                          },
                        ),
                ),
              ),
              Flexible(
                flex: 0,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        song.title,
                        style: Theme.of(context).textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        song.artist,
                        style: const TextStyle(color: mint),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 14),
                      StreamBuilder<Duration?>(
                        stream: playback.player.durationStream,
                        builder: (context, snapshot) {
                          final duration =
                              snapshot.data ?? Duration(seconds: song.seconds);
                          final maximum = duration.inMilliseconds
                              .clamp(1, 1000000000)
                              .toDouble();
                          return StreamBuilder<Duration>(
                            stream: playback.player.positionStream,
                            builder: (context, _) {
                              final position =
                                  (seekValue ??
                                          playback.position.inMilliseconds
                                              .toDouble())
                                      .clamp(0.0, maximum);
                              return Column(
                                children: [
                                  LiquidGlass(
                                    radius: 20,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    blur: 12,
                                    child: Slider(
                                      value: position,
                                      max: maximum,
                                      onChanged: playback.loading
                                          ? null
                                          : (value) => setState(
                                              () => seekValue = value,
                                            ),
                                      onChangeEnd: (value) {
                                        setState(() => seekValue = null);
                                        unawaited(
                                          playback.seek(
                                            Duration(
                                              milliseconds: value.round(),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        durationLabel(
                                          Duration(
                                            milliseconds: position.round(),
                                          ),
                                        ),
                                      ),
                                      Text(durationLabel(duration)),
                                    ],
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          StreamBuilder<bool>(
                            stream: playback.player.shuffleModeEnabledStream,
                            builder: (context, snapshot) {
                              final enabled = snapshot.data ?? false;
                              return LiquidGlassButton(
                                tooltip: enabled ? '关闭随机播放' : '开启随机播放',
                                icon: Icon(
                                  Icons.shuffle,
                                  color: enabled ? mint : null,
                                ),
                                selected: enabled,
                                onPressed: playback.loading
                                    ? null
                                    : () => playback.setShuffle(!enabled),
                              );
                            },
                          ),
                          LiquidGlassButton(
                            tooltip: '上一首',
                            icon: const Icon(Icons.skip_previous_rounded),
                            onPressed: playback.loading
                                ? null
                                : () => playback.skipAdjacent(previous: true),
                          ),
                          PlayButton(playback, large: true),
                          LiquidGlassButton(
                            tooltip: '下一首',
                            icon: const Icon(Icons.skip_next_rounded),
                            onPressed: playback.loading
                                ? null
                                : () => playback.skipAdjacent(previous: false),
                          ),
                          StreamBuilder<LoopMode>(
                            stream: playback.player.loopModeStream,
                            builder: (context, snapshot) {
                              final mode = snapshot.data ?? LoopMode.off;
                              return LiquidGlassButton(
                                tooltip: switch (mode) {
                                  LoopMode.off => '顺序播放，切换为列表循环',
                                  LoopMode.all => '列表循环，切换为单曲循环',
                                  LoopMode.one => '单曲循环，切换为顺序播放',
                                },
                                icon: Icon(
                                  mode == LoopMode.one
                                      ? Icons.repeat_one
                                      : Icons.repeat,
                                  color: mode == LoopMode.off ? null : mint,
                                ),
                                selected: mode != LoopMode.off,
                                onPressed: playback.loading
                                    ? null
                                    : playback.cycleLoop,
                              );
                            },
                          ),
                        ],
                      ),
                      StreamBuilder<PlayerState>(
                        stream: playback.player.playerStateStream,
                        builder: (context, snapshot) {
                          final state =
                              snapshot.data ?? playback.player.playerState;
                          final message =
                              playback.error ??
                              (playback.loading
                                  ? '正在连接音频…'
                                  : state.playing &&
                                        state.processingState ==
                                            ProcessingState.buffering
                                  ? '正在缓冲…'
                                  : null);
                          if (message == null) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(message, textAlign: TextAlign.center),
                          );
                        },
                      ),
                      const SizedBox(height: 4),
                      TextButton.icon(
                        icon: const Icon(Icons.queue_music),
                        label: Text('队列 ${playback.queue.length}'),
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          builder: (sheetContext) => SafeArea(
                            child: ListView.builder(
                              itemCount: playback.queue.length,
                              itemBuilder: (_, index) => ListTile(
                                selected: index == playback.index,
                                title: Text(playback.queue[index].title),
                                subtitle: Text(playback.queue[index].artist),
                                onTap: () {
                                  Navigator.pop(sheetContext);
                                  unawaited(playback.skip(index));
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
