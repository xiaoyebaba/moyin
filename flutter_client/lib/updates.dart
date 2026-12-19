import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'liquid_glass.dart';

const androidBridge = MethodChannel('moyin/android');

int? compareVersions(String first, String second) {
  final pattern = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$');
  final left = pattern.firstMatch(first);
  final right = pattern.firstMatch(second);
  if (left == null || right == null) return null;
  for (var index = 1; index <= 3; index++) {
    final order = int.parse(left[index]!).compareTo(int.parse(right[index]!));
    if (order != 0) return order;
  }
  return 0;
}

Future<String?> _availableUpdate() async {
  final current = await androidBridge.invokeMethod<String>('version');
  if (current == null || compareVersions(current, current) == null) {
    throw const FormatException('Unknown app version');
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    return await (() async {
      final request = await client.getUrl(
        Uri.https('api.github.com', '/repos/xiaoyebaba/moyin/releases', {
          'per_page': '20',
        }),
      );
      request.headers.set('Accept', 'application/vnd.github+json');
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != 200) {
        throw const HttpException('GitHub releases unavailable');
      }
      final releases =
          jsonDecode(await utf8.decoder.bind(response).join()) as List<dynamic>;
      String? newest;
      for (final release in releases.whereType<Map<String, dynamic>>()) {
        final tag = release['tag_name'];
        if (release['draft'] == true ||
            tag is! String ||
            !tag.startsWith('v') ||
            (compareVersions(tag, newest ?? current) ?? 0) <= 0) {
          continue;
        }
        final assets = release['assets'];
        if (assets is List &&
            assets.whereType<Map>().any(
              (asset) =>
                  asset['name'] == 'Moyin.apk' && asset['state'] == 'uploaded',
            )) {
          newest = tag;
        }
      }
      return newest;
    })().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

class UpdateButton extends StatelessWidget {
  const UpdateButton({super.key});

  @override
  Widget build(BuildContext context) => LiquidGlassButton(
    tooltip: '检查更新',
    icon: const Icon(Icons.system_update_alt),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (_) => const _UpdateDialog(),
    ),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog();
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  late final check = _availableUpdate();
  bool working = false;
  String? feedback;

  Future<void> run(String method, [Map<String, String>? arguments]) async {
    setState(() {
      working = true;
      feedback = null;
    });
    try {
      await androidBridge.invokeMethod<void>(method, arguments);
      if (mounted && method == 'downloadUpdate') {
        setState(() => feedback = '已开始下载。完成后可从系统通知或下载目录打开 APK 安装。');
      }
    } on PlatformException {
      if (mounted) setState(() => feedback = '无法完成操作，请从 GitHub 下载。');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: check,
    builder: (context, snapshot) {
      final version = snapshot.data;
      return AlertDialog(
        title: const Text('检查更新'),
        content: Text(
          feedback ??
              (snapshot.connectionState != ConnectionState.done
                  ? '正在查询 GitHub…'
                  : snapshot.hasError
                  ? '无法读取 GitHub 版本。私有仓库需要用有权限的账号登录。'
                  : version == null
                  ? '当前已是最新版本。'
                  : '发现 $version，下载后由 Android 确认安装。'),
        ),
        actions: [
          TextButton(
            onPressed: working ? null : () => run('openReleases'),
            child: const Text('打开 GitHub'),
          ),
          if (version != null && feedback == null)
            FilledButton(
              onPressed: working
                  ? null
                  : () => run('downloadUpdate', {
                      'url':
                          'https://github.com/xiaoyebaba/moyin/releases/download/$version/Moyin.apk',
                    }),
              child: const Text('下载 APK'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      );
    },
  );
}
