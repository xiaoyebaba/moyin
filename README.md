# 墨音

墨音是用 Flutter 编写的 Android 音乐客户端，可连接 Navidrome 和兼容 OpenSubsonic 的自建服务器。

- 浏览专辑、歌手、歌单和收藏，搜索曲库。
- 串流播放，支持队列、随机、循环和 Android 系统媒体控制。
- 显示服务器提供的普通歌词和同步歌词，点击歌词跳到对应时间。

[构建与测试](flutter_client/README.md)

[Android 正式版下载](https://github.com/xiaoyebaba/moyin/releases) · [隐私说明](PRIVACY.md)

## HotDownloader 按需补齐曲库

搜索先查 Navidrome。曲库没有结果时，已配置入库服务的墨音会搜索服务器启用的在线曲源。使用「歌名 - 歌手」并且只有一个精确结果时自动排队，多个版本由用户选择。相同曲目会复用已有任务，墨音可查看下载、标签处理和索引状态。

HotDownloader 把文件下载到工作区 `build-test/moyin-import/staging`。入库服务等下载完成后，通过 Music-Tagger 写入标签。启用 `MOYIN_ONLINE_TAGS=1` 后，再从 iTunes 获取封面、从 LRCLIB 获取歌词。文件校验通过后放入 Navidrome 曲库的 `Online`，触发增量扫描并确认索引后才显示「已入库」。

### 在当前工作区运行

将 `tools/hotdownloader/import.env.example` 复制为同目录的 `import.env`，填入本机路径、两个不同的令牌，以及有权使用的在线曲源。若已运行旧容器，可将 `HOTDOWNLOADER_DATA_MOUNT` 指向原数据目录以保留下载设置和任务记录。切换下载挂载前先等现有下载完成。以下命令从仓库根目录运行。

```powershell
$state = New-Item -ItemType Directory -Force 'build-test/moyin-import/staging'
New-Item -ItemType File -Force (Join-Path $state '.hotdownloader-mounted')
docker compose --project-directory . --env-file tools/hotdownloader/import.env -f tools/hotdownloader/compose.yaml up -d
node --env-file=tools/hotdownloader/import.env tools/hotdownloader/import-service.mjs
```

给手机或外网使用时，将 HTTPS 子域名指向 `127.0.0.1:8788`。墨音在「设置在线入库服务」中填 HTTPS 地址和 `MOYIN_IMPORT_TOKEN`。下载器管理界面仍在 `127.0.0.1:8787`，使用独立的 `HOTDOWNLOADER_TOKEN`。

### 可选的备用下载

服务器管理员有获准集成的下载接口时，可在本机私有环境文件设置 `MOYIN_BACKUP_DOWNLOAD_URL` 和独立的 `MOYIN_BACKUP_DOWNLOAD_TOKEN`，然后重启入库服务。墨音从候选歌曲的下载按钮打开「常规下载」和「备用下载」。设置留空时，下载按钮继续走 HotDownloader。自动精确匹配也继续走 HotDownloader。要手动选择方式，可以只用歌名搜索，再从候选列表点下载。

接口须接受 HTTPS `POST` 和自己的 Bearer 令牌，请求 JSON 包含 `platform`、`songId` 和 `quality`，成功时直接返回已授权的完整 MP3 或 FLAC 音频，`Content-Type` 为 `audio/mpeg` 或 `audio/flac`。服务端不跟随重定向。备用下载复用原有暂存、音频校验、标签写入和 Navidrome 扫描流程。

## 服务器曲库标签

曲库标签和新歌入库统一使用 [Music-Tagger](https://github.com/quanjindeng/Music-Tagger)。它通过 Music-Tagger 的 mutagen 写入 MP3、FLAC 等音频标签，联网时从 iTunes 获取封面并从 LRCLIB 获取歌词。旧的 `embed-library-tags.mjs` 已移除。

Music-Tagger 镜像配置在 `tools/music-tagger/`。新歌入库服务会调用批处理入口，默认只写入下载任务提供的标题、艺术家和专辑。设置 `MOYIN_ONLINE_TAGS=1` 后，同时查询封面和歌词。文件写入前仍在暂存目录完成，校验通过后再移动到 Navidrome 的 `Online` 目录。

整库处理可以按十首一批运行。先用预览确认文件名解析和标签来源，确认后再去掉 `--dry-run` 写入。

```powershell
$tagger = 'moyin-music-tagger:local'
$library = 'D:\NavidromeMusic\音乐'
$offset = 0
$docker = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'

# 构建镜像
& $docker build -t $tagger .\tools\music-tagger

# 预览当前十首，不改文件
$preview = @('run', '--rm', '--entrypoint', 'python', '-v', "${library}:/library", $tagger,
  '/opt/music-tagger/library_tagger.py', '--library', '/library', '--offset', "$offset",
  '--limit', '10', '--dry-run')
& $docker @preview

# 确认后写入同一批
$apply = @('run', '--rm', '--entrypoint', 'python', '-v', "${library}:/library", $tagger,
  '/opt/music-tagger/library_tagger.py', '--library', '/library', '--offset', "$offset",
  '--limit', '10')
& $docker @apply
```

每处理下一批，将 `$offset` 增加 10。`--clear-tags` 会删除原标签后重写，整库处理前建议保留已有备份。文件改名默认关闭，避免影响 Navidrome 的路径和播放记录。
