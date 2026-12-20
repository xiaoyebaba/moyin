# 墨音听众注册

注册和求曲服务在 `127.0.0.1:4540` 监听，用 Navidrome 的本机账号管理接口创建普通听众。Navidrome 按服务器的默认音乐库设置分配访问权限。邀请码默认有效七天，每个码可注册一个账号。

在音乐项目目录中，用运行 Navidrome 的 Windows 用户打开 PowerShell，执行以下命令。管理员密码由 PowerShell 隐藏输入，通过验证后由 Windows DPAPI 加密保存在该用户的本地应用数据目录。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\registration\registration.ps1 configure-download
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\registration\registration.ps1 configure
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\registration\registration.ps1 serve
```

`configure-download` 创建 go-music-dl 的随机强密码本机管理员账号，并通过 Windows DPAPI 保存。求曲者登录时使用自己的 Navidrome 账号。

注册与求曲均通过 [网站入口](https://music.moyin.us.ci/register/) 使用，求曲页路径为 `/register/request/`。登录时使用 Navidrome 账号。输入歌名、可选歌手和版本提示后，求曲者从网易云、QQ、酷我、酷狗和咪咕的候选中选择一个版本。

确认候选会把单首歌曲加入 go-music-dl 下载队列。求曲历史按服务内部的队列请求编号显示排队、下载中、成功或失败状态，不暴露其他人的任务。下载目录为 `D:\NavidromeMusic\_待入库\下载`，位于 Navidrome 扫描目录内。

go-music-dl 只绑定本机 `127.0.0.1:8090`。它的管理账号仅供注册服务提交下载任务，求曲者无法查看或调用通用下载队列。

在现有 Cloudflare Tunnel 中，为 `music.moyin.us.ci` 添加路径规则 `^/register(/.*)?$`，将目标设为 `http://127.0.0.1:4540`。将这条规则放在当前转发到 Navidrome 的同域名通用规则上方。确认 [公网注册页](https://music.moyin.us.ci/register/) 和 [Navidrome 登录页](https://music.moyin.us.ci/app/) 均可访问后，再生成并发放邀请链接。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\registration\registration.ps1 invite
```

在 `invite` 后加上天数可指定有效期，支持 1 至 30 天。把命令输出的完整链接发给一位朋友即可。如果创建请求超时且服务无法确认结果，先请朋友尝试登录，再根据结果决定是否给他发一条新链接。
