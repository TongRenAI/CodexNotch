# Codex 刘海

[English](README.md) · **简体中文** · [下载 Apple 芯片版](https://github.com/TongRenAI/CodexNotch/releases/latest)

不用切回 Codex，也能看到本周还剩多少额度、哪些任务在运行、哪条会话需要你回复。Codex 刘海是一个用 Swift、AppKit 和 Metal 编写的独立 macOS 工具。

<p align="center"><img src="Docs/running.gif" width="352" alt="左侧显示本周剩余额度，右侧蓝环围绕任务数旋转"></p>

![左侧额度与提醒面板和右侧最近会话列表，均使用虚构示例](Docs/panels-zh.png)

*图中并排展示两个面板，所有数据和会话标题均为示例。*

## 开始使用

1. 先打开 Codex 桌面端并登录。刘海依赖本机的桌面进程（`com.openai.codex`）和兼容的 Codex 命令行客户端。桌面端未运行时，刘海会自动退出。
2. 在搭载 **Apple 芯片、运行 macOS 13 或更高版本**的 Mac 上，从[发布页](https://github.com/TongRenAI/CodexNotch/releases)下载 `CodexNotch-1.13-macOS-arm64.zip`，解压并把 `CodexNotch.app` 移到“应用程序”文件夹。
3. 打开 Codex 刘海。点**左侧数字**看额度、提醒和特效，点**右侧数字**看最近会话。没有刘海的屏幕会在菜单栏下方居中显示。

安装包使用本地临时签名，尚未经过 Apple 公证。首次打开时，macOS 可能会拦截。请先核对文件，确认来源可信后再参考 [Apple 的安全打开说明](https://support.apple.com/zh-cn/102445)，也可以自行编译。

```sh
shasum -a 256 ~/Downloads/CodexNotch-1.13-macOS-arm64.zip
```

1.13 版安装包的 SHA-256 为 `d8eacf9db281267fa9002f3430208d0d28d685e5b3b7336b91f6a72a1fde20da`。

## 看懂两侧提示

| 显示 | 含义 |
| --- | --- |
| 左侧数字 | 本周剩余百分比。剩余不超过 25% 时变黄，不超过 10% 时变红。数据过旧也可能显示黄色。 |
| 左侧小点 | 新增重置卡短暂闪绿。7 天内到期显示黄点，3 天内显示红点。蓝点表示公开重置消息，空心蓝点表示已读。 |
| 蓝色数字和转动的蓝环 | 有任务运行。数字是全部未结束的会话数，包含等待回复的会话。 |
| 橙色数字 | 点开看「待处理」。橙环静止表示全部暂停等待。蓝环仍转表示工作还可以继续，包括同一会话边提问边运行的情况。答复记录有时会稍晚同步。 |
| 右侧金点 | 有未读会话。空闲时，金色 0 表示有未读，灰色 0 表示已读完。 |

**最近**首屏最多显示 10 条，向下滚动查看更早的会话。点「待处理」或「未读」会依次定位，点具体标题才会打开对应会话。本机与 SSH 会话在同一列表中，远端状态取决于桌面端的本地索引。

左面板顶部的**星光按钮**控制数字呼吸、转圈和闪动。关闭后保留静态提示，通知与完成特效仍可单独使用。右键点任一侧数字可以临时隐藏 10 秒。

## 完成特效

用触控板横滑、鼠标滚轮、拖动卡片或下方滑条连续浏览，松手停在当前位置。点卡片选中，点 ▶ 预览 8 秒。点「随机」可让每款特效在一轮中各播放一次。右键点卡片可以隐藏或恢复特效。

<table>
  <tr>
    <td align="center"><img width="240" src="Assets/Thumbnails/fireworks.png" alt="月夜烟花"><br>月夜烟花</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/aurora.png" alt="极光星瀑"><br>极光星瀑</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/orbit.png" alt="引力星环"><br>引力星环</td>
  </tr>
  <tr>
    <td align="center"><img width="240" src="Assets/Thumbnails/blossom.png" alt="月下昙花"><br>月下昙花</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/lycoris.png" alt="彼岸余烬"><br>彼岸余烬</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/sakura.png" alt="水墨樱花"><br>水墨樱花</td>
  </tr>
  <tr>
    <td align="center"><img width="240" src="Assets/Thumbnails/sword.png" alt="一剑破云"><br>一剑破云</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/convergence.png" alt="万剑归宗"><br>万剑归宗</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/thunder.png" alt="暗金雷霆"><br>暗金雷霆</td>
  </tr>
  <tr>
    <td align="center"><img width="240" src="Assets/Thumbnails/landscape.png" alt="山水画卷"><br>山水画卷</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/rainbow.png" alt="雨霁彩虹"><br>雨霁彩虹</td>
    <td align="center">⤨ &nbsp; 随机播放<br>每轮各播一次</td>
  </tr>
</table>

默认开启自动播放。20 秒内的多次完成会合并播放，透明画面不拦截点击。工具遵循系统的「减少动态效果」设置。系统首选语言为中文时界面使用简体中文，其他语言使用英文。切换语言后请重新打开刘海。

## 提醒和隐私

全新安装时两项通知都**默认关闭**。需要提醒时再打开对应开关并允许通知。

- **重置卡**根据客户端返回的可用卡和到期时间，在运行期间按当地时间每天 10:10 和 14:10 核对，提前 7 天和 3 天安排本地提醒。工具不会自动兑换。
- **重置预告**每约 10 分钟查看 [Codex Reset](https://codex-reset.com/)，每约 30 分钟查看 [Codex Radar](https://codexradar.com/)，识别可核对的 [Tibo 原帖](https://x.com/thsottiaux)。消息可能有延迟或遗漏，个人额度请在[官方用量页](https://chatgpt.com/settings/usage)确认。
- **本地数据**包括 `~/.codex` 下的会话索引、近期标题、当前轮次的事件记录、侧边栏已读状态和桌面端完成日志。工具只读这些记录。额度通过已登录的本机客户端调用 `account/rateLimits/read` 获取，无需额外 API 密钥。公开消息查询不携带账号、额度或会话内容。工具不接入统计服务。
- 部分功能依赖桌面端内部数据格式。格式变化时，显示可能不完整或暂时不可用，未知数据以横线表示。分享实际界面截图前，请先遮挡真实标题和项目名。

## 自行编译

安装带 macOS SDK 和 Swift 的 Xcode 或命令行工具。测试另需 Python 3。构建无需安装第三方依赖。

```sh
git clone https://github.com/TongRenAI/CodexNotch.git
cd CodexNotch
./build.sh
open ./CodexNotch.app
```

`./test.sh` 使用模拟数据离线测试。在已登录的图形桌面运行 `./preview.sh` 可测试面板交互，`./screenshots.sh` 生成中英文图片。运行 `./verify-indicators.sh` 检查指示灯，`./verify-fireworks.sh` 验证特效。后者会在已连接的显示器上播放动画。

<details>
<summary>可选设置，跟随 Codex 启动</summary>

默认在打开 Codex 后手动启动刘海。若要跟随启动，请把应用放到 `~/Applications/CodexNotch.app`，然后在源码目录执行一次下列命令。

```sh
mkdir -p "$HOME/Library/LaunchAgents"
job="$HOME/Library/LaunchAgents/io.github.codexnotch.app.follow.plist"
python3 Tools/MakeFollowJob.py "$job"
launchctl bootstrap "gui/$(id -u)" "$job"
```

这会安装一个当前用户的 LaunchAgent，监听桌面端启动文件的变化。刘海只在 Codex 运行期间工作。单独退出刘海后，可手动重新打开或重启 Codex。如需取消跟随启动，执行下列命令。

```sh
job="$HOME/Library/LaunchAgents/io.github.codexnotch.app.follow.plist"
launchctl bootout "gui/$(id -u)" "$job"
mv "$job" "$HOME/.Trash/"
```

</details>

## 许可和署名

项目代码采用 [MIT 许可](LICENSE)。随附的月面贴图来自 [NASA 科学可视化工作室](https://svs.gsfc.nasa.gov/4720/)，遵循单独的[署名和使用说明](Assets/SOURCE.txt)。本项目由社区独立开发，与 OpenAI 或 NASA 没有关联。
