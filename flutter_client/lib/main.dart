import 'dart:async';
import 'dart:convert';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lyrics.dart';
import 'lyrics_view.dart';
import 'playback.dart';
import 'subsonic.dart';

const mint = Color(0xff70e6bb);
const background = Color(0xff0c1418);
const panel = Color(0xff17262b);
const appName = '墨音';

Future<void> main() => launch();

Future<void> launch({String loginKey = 'server_login'}) async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'cn.yinliu.yinliu_flutter.playback',
    androidNotificationChannelName: '$appName 播放',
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
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: mint,
        brightness: Brightness.dark,
      ).copyWith(primary: mint, surface: panel),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: background,
        indicatorColor: Color(0xff254339),
        elevation: 0,
        height: 62,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: panel,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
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
              const SizedBox(height: 24),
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
  });
  final Subsonic? server;
  final String id;
  final double size;
  final IconData icon;

  @override
  State<Cover> createState() => _CoverState();
}

class _CoverState extends State<Cover> {
  Uri? url;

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
        oldWidget.size != widget.size) {
      prepare();
    }
  }

  void prepare() {
    url = widget.id.isEmpty
        ? null
        : widget.server?.cover(widget.id, (widget.size * 2).round());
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
        child: url == null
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

String errorMessage(Object error) =>
    error is ServerError ? error.message : '操作失败，请稍后重试';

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

class CollectionPage<T> extends StatefulWidget {
  const CollectionPage({
    super.key,
    required this.title,
    required this.load,
    required this.render,
  });
  final String title;
  final Future<T> Function() load;
  final Widget Function(T) render;
  @override
  State<CollectionPage<T>> createState() => _CollectionPageState<T>();
}

class _CollectionPageState<T> extends State<CollectionPage<T>> {
  late Future<T> data = widget.load();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: LoadingView<T>(
      future: data,
      render: widget.render,
      retry: () {
        final next = widget.load();
        setState(() {
          data = next;
        });
      },
    ),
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
  final query = TextEditingController();
  final pendingStars = <String>{};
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
      results = next;
    });
  }

  void showPlayer() => unawaited(
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(server: server, playback: playback),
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
              load: () => server.songs(
                playlist ? 'getPlaylist' : 'getAlbum',
                type,
                playlist ? 'entry' : 'song',
                {'id': id},
              ),
              render: songList,
            ),
          ),
        ),
      );
    }
  }

  Widget collectionTile(Json item, String type) => ListTile(
    leading: Cover(
      server,
      text(item, 'coverArt'),
      size: 48,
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
    ),
    subtitle: text(item, 'artist').isEmpty ? null : Text(text(item, 'artist')),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => openCollection(item, type),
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
              color: panel,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => openCollection(item, type),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Cover(server, text(item, 'coverArt'), size: width),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 9),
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
    return ListTile(
      leading: Cover(server, song.cover, size: 48),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: IconButton(
        tooltip: '切换收藏',
        icon: const Icon(Icons.favorite_border),
        onPressed: () => toggleFavorite(song),
      ),
      onTap: () => play(songs, index),
    );
  }

  Widget songList(List<Song> songs) => songs.isEmpty
      ? const Center(child: Text('暂无歌曲'))
      : ListView.builder(
          itemCount: songs.length,
          itemBuilder: (_, index) => songTile(songs, index),
        );

  Widget libraryBody() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('专辑')),
              ButtonSegment(value: 1, label: Text('歌手')),
              ButtonSegment(value: 2, label: Text('歌单')),
            ],
            selected: {category},
            onSelectionChanged: (selection) => setState(() {
              category = selection.first;
              loadCollection();
            }),
          ),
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
        child: TextField(
          controller: query,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => search(),
          decoration: InputDecoration(
            labelText: '搜索歌曲、专辑或歌手',
            suffixIcon: IconButton(
              tooltip: '搜索',
              icon: const Icon(Icons.search),
              onPressed: search,
            ),
          ),
        ),
      ),
      Expanded(
        child: results == null
            ? const Center(child: Text('输入关键词搜索曲库'))
            : LoadingView<Json>(
                future: results!,
                retry: search,
                render: (data) {
                  final songs = objects(data['song'])
                      .map(Song.new)
                      .where((song) => song.id.isNotEmpty)
                      .toList();
                  final albums = objects(data['album']);
                  final artists = objects(data['artist']);
                  if (songs.isEmpty && albums.isEmpty && artists.isEmpty) {
                    return const Center(child: Text('未找到匹配结果'));
                  }
                  return ListView(
                    children: [
                      if (songs.isNotEmpty) const ListTile(title: Text('歌曲')),
                      for (var index = 0; index < songs.length; index++)
                        songTile(songs, index),
                      if (albums.isNotEmpty) const ListTile(title: Text('专辑')),
                      for (final album in albums)
                        collectionTile(album, 'album'),
                      if (artists.isNotEmpty) const ListTile(title: Text('歌手')),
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        [appName, '搜索', '收藏'][page],
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      actions: [
        IconButton(
          onPressed: closing ? null : logout,
          tooltip: '退出服务器',
          icon: const Icon(Icons.logout_outlined),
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
        _ => libraryBody(),
      },
    ),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListenableBuilder(
          listenable: playback,
          builder: (context, _) {
            final song = playback.current;
            if (song == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Material(
                color: panel,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: Cover(server, song.cover, size: 42),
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
                ),
              ),
            );
          },
        ),
        NavigationBar(
          selectedIndex: page,
          onDestinationSelected: (target) => setState(() {
            page = target;
            if (target == 2) favorites = loadFavorites();
          }),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.library_music_outlined),
              label: '曲库',
            ),
            NavigationDestination(icon: Icon(Icons.search), label: '搜索'),
            NavigationDestination(
              icon: Icon(Icons.favorite_border),
              label: '收藏',
            ),
          ],
        ),
      ],
    ),
  );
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
      final loading =
          playback.loading ||
          state.processingState == ProcessingState.buffering;
      final icon = loading
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(playing ? Icons.pause : Icons.play_arrow);
      final label = playing ? '暂停' : '播放';
      return large
          ? IconButton.filled(
              tooltip: label,
              iconSize: 36,
              onPressed: loading ? null : playback.toggle,
              icon: icon,
            )
          : IconButton(
              tooltip: label,
              onPressed: loading ? null : playback.toggle,
              icon: icon,
            );
    },
  );
}

String durationLabel(Duration time) =>
    '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.server, required this.playback});
  final Subsonic server;
  final Playback playback;
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  double? seekValue;
  bool showLyrics = false;
  final lyricRequests = <String, Future<Lyrics>>{};
  Playback get playback => widget.playback;

  Widget lyricPanel(Song song) => LoadingView<Lyrics>(
    key: ValueKey(song.id),
    future: lyricRequests.putIfAbsent(
      song.id,
      () => widget.server.lyrics(song),
    ),
    retry: () => setState(() {
      lyricRequests[song.id] = widget.server.lyrics(song);
    }),
    render: (lyrics) => lyrics.lines.isEmpty
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                '服务器没有这首歌的歌词\n可在音乐目录添加同名 .lrc 后重新扫描',
                textAlign: TextAlign.center,
              ),
            ),
          )
        : LyricsView(
            key: ObjectKey(lyrics),
            lyrics: lyrics,
            playback: playback,
          ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('正在播放'),
      actions: [
        IconButton(
          tooltip: showLyrics ? '显示封面' : '歌词',
          isSelected: showLyrics,
          onPressed: () => setState(() => showLyrics = !showLyrics),
          icon: const Icon(Icons.lyrics_outlined),
          selectedIcon: const Icon(Icons.album_outlined),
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
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            color: panel,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: lyricPanel(song),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.biggest.shortestSide
                                .clamp(0.0, 380.0);
                            return Center(
                              child: Cover(
                                widget.server,
                                song.cover,
                                size: width,
                              ),
                            );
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
                                  Slider(
                                    value: position,
                                    max: maximum,
                                    onChanged: playback.loading
                                        ? null
                                        : (value) =>
                                              setState(() => seekValue = value),
                                    onChangeEnd: (value) {
                                      setState(() => seekValue = null);
                                      unawaited(
                                        playback.seek(
                                          Duration(milliseconds: value.round()),
                                        ),
                                      );
                                    },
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
                              return IconButton(
                                tooltip: enabled ? '关闭随机播放' : '开启随机播放',
                                icon: Icon(
                                  Icons.shuffle,
                                  color: enabled ? mint : null,
                                ),
                                onPressed: playback.loading
                                    ? null
                                    : () => playback.setShuffle(!enabled),
                              );
                            },
                          ),
                          IconButton(
                            tooltip: '上一首',
                            icon: const Icon(Icons.skip_previous),
                            onPressed: playback.loading
                                ? null
                                : () => playback.skipAdjacent(previous: true),
                          ),
                          PlayButton(playback, large: true),
                          IconButton(
                            tooltip: '下一首',
                            icon: const Icon(Icons.skip_next),
                            onPressed: playback.loading
                                ? null
                                : () => playback.skipAdjacent(previous: false),
                          ),
                          StreamBuilder<LoopMode>(
                            stream: playback.player.loopModeStream,
                            builder: (context, snapshot) {
                              final mode = snapshot.data ?? LoopMode.off;
                              return IconButton(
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
                                onPressed: playback.loading
                                    ? null
                                    : playback.cycleLoop,
                              );
                            },
                          ),
                        ],
                      ),
                      if (playback.error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Text(
                            playback.error!,
                            textAlign: TextAlign.center,
                          ),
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
