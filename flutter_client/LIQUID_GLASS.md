# 液态玻璃

墨音用 [`liquid_glass_widgets`](https://pub.dev/packages/liquid_glass_widgets) 提供的 `GlassContainer` 和 `GlassButton` 绘制玻璃表面。依赖锁定为 `1.17.1`，Android 和 iOS 通过 Flutter 共用这些组件。

- `LiquidGlassBackdrop` 绘制应用背景、柔和环境光和渐变。
- `LiquidGlass` 使用库的 `GlassContainer` 与 iOS 26 玻璃材质，支持圆角、内边距、模糊和染色设置。
- `LiquidGlassButton` 使用库的 `GlassButton.custom`，提供选中、强调和禁用状态。
- 组件根据 Material 主题选择 iOS 26 浅色或深色参数，并请求标准画质。

登录面板、曲库筛选、搜索框、迷你播放器、歌词面板和播放操作使用玻璃组件。歌曲列表保留普通表面，减少重复的 GPU 效果。

Flutter 3.50.3 在 Windows 构建时会对依赖中的片元 shader 发出兼容性警告；Android release 构建已验证可以完成。最终折射效果仍取决于设备 GPU 和渲染后端。
