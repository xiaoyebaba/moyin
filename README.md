# 墨音

墨音是用 Flutter 编写的 Android 音乐客户端，可连接 Navidrome 和兼容 OpenSubsonic 的自建服务器。

- 浏览专辑、歌手、歌单和收藏，搜索曲库。
- 串流播放，支持队列、随机、循环和 Android 系统媒体控制。
- 显示服务器提供的普通歌词和同步歌词，点击歌词跳到对应时间。

[构建与测试](flutter_client/README.md)

[Android 正式版下载](https://github.com/xiaoyebaba/moyin/releases) · [隐私说明](PRIVACY.md)

## HotDownloader 按需补齐曲库

搜索先查 Navidrome。曲库没有结果时，已配置入库服务的墨音会搜索服务器启用的在线曲源。使用「歌名 - 歌手」并且只有一个精确结果时自动排队，多个版本由用户选择。相同曲目会复用已有任务，墨音可查看下载、标签处理和索引状态。

HotDownloader 把文件下载到工作区 `build-test/moyin-import/staging`。入库服务等下载完成，再嵌入随音频提供的 LRC 和封面，补写标签并校验 MP3 或 FLAC。设置 `MOYIN_ONLINE_TAGS=1` 后，服务器还会用歌名和歌手查询 iTunes 和 LRCLIB 补齐缺失信息。文件校验通过后放入 Navidrome 曲库的 `Online`，触发增量扫描并确认索引后才显示「已入库」。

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

在 Navidrome 所在主机执行 `tools/embed-library-tags.mjs`。需要 Node.js 24 以及 `ffmpeg`、`ffprobe`。用 `--bin` 指定这两个程序所在目录。`--library` 填 Navidrome 的音乐目录。

```powershell
node tools/embed-library-tags.mjs preview --library 'D:\Music' --report 'D:\MoyinTags\preview.jsonl'
node tools/embed-library-tags.mjs preview --library 'D:\Music' --report 'D:\MoyinTags\preview.jsonl' --online --limit 12
node tools/embed-library-tags.mjs apply --library 'D:\Music' --report 'D:\MoyinTags\preview.jsonl' --backup 'D:\MoyinTags\originals' --limit 12
```

本地预览支持 MP3 和 FLAC，识别同名 LRC 和 JPG、JPEG 或 PNG。启用 `--online` 会向 iTunes 和 LRCLIB 发送歌名、歌手进行搜索，由服务器比对原曲时长。匹配唯一时补齐缺失的发行标签、封面和同步歌词。可用 `--country` 指定 iTunes 地区，默认 `CN`。重复运行同一预览可继续处理未查过的曲目。报告含曲库信息，请存放在本机。

确认预览后再运行 `apply`。写入前备份原件，写入后核对输出标签和音频数据。纯文本歌词可升级为带时间戳的歌词，旧歌词仍保存在原件备份中。修改完成后，在 Navidrome 后台重新扫描曲库。
