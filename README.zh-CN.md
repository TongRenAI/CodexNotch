# Codex 刘海

[English](README.md) · **简体中文** · [下载 Apple 芯片版](https://github.com/TongRenAI/CodexNotch/releases/latest)

不用切回 Codex，也能看到本周还剩多少额度、哪些任务在运行、哪条会话需要你回复。Codex 刘海是一个用 Swift、AppKit 和 Metal 编写的独立 macOS 工具。

<p align="center"><img src="Docs/running.gif" width="352" alt="左侧显示本周剩余额度，右侧蓝环围绕任务数旋转"></p>

**简体中文** · 左侧是额度与重置预告，右侧是任务进度、待处理提问和未读回复。

![中文版效果图，左侧显示尚未确认的未来重置，右侧可忽略本次提问](Docs/panels-zh.png)

*图中的会话、日期和额度均为模拟数据。[查看英文效果图](Docs/panels-en.png)*

## 开始使用

刘海跟随 Mac 的首选语言。中文环境显示简体中文，其他语言环境显示英文。切换语言后请重新打开刘海。

1. 先打开 Codex 桌面端并登录。刘海依赖本机的桌面进程（`com.openai.codex`）和兼容的 Codex 命令行客户端。桌面端未运行时，刘海会自动退出。
2. 在搭载 **Apple 芯片、运行 macOS 13 或更高版本**的 Mac 上，从[发布页](https://github.com/TongRenAI/CodexNotch/releases)下载 `CodexNotch-1.13.9-macOS-arm64.zip`，解压并把 `CodexNotch.app` 移到“应用程序”文件夹。
3. 打开 Codex 刘海。点**左侧数字**看额度、提醒和特效，点**右侧数字**看最近会话。没有刘海的屏幕会在菜单栏下方居中显示。

安装包使用本地临时签名，尚未经过 Apple 公证。首次打开时，macOS 可能会拦截。请先核对文件，确认来源可信后再参考 [Apple 的安全打开说明](https://support.apple.com/zh-cn/102445)，也可以自行编译。

```sh
shasum -a 256 ~/Downloads/CodexNotch-1.13.9-macOS-arm64.zip
```

1.13.9 版安装包的 SHA-256 为 `fec2a3b49668e62b62f6e5eec4a2940550378dacc64545e4dec5534c03322d12`。

## 看懂两侧提示

**左边看本周还剩多少，右边看任务是否在跑。** 右边数字变橙时，点开「待处理」。右上角出现金点时，点开「未读」。

![左侧的额度环、重置卡和公开消息，与右侧的运行、等待、未读、空闲和未知状态](Docs/indicators-zh.png)

### 左侧 · 本周额度和提醒

| 数字、环或小点 | 含义 |
| --- | --- |
| 白字、薄荷绿环 | 剩余 26% 至 100%。环越长，剩余额度越多。深灰底环表示已用部分。 |
| 琥珀黄字和环 | 剩余 11% 至 25%。刷新出错或读数超过 7 分钟时，只要旧值仍有效，也优先显示黄色。 |
| 珊瑚红字和环 | 剩余 0% 至 10%。到 0 时只剩底环和红色数字。 |
| 白色或琥珀黄色的 `—`、灰底环 | 白色表示等待读数，黄色表示数据已旧或读取出错。读数满 30 分钟或已到重置时间就不再显示旧百分比。 |
| 绿点、黄点、红点 | 新增可用重置卡时短暂亮绿点。按最早到期的卡计算，进入最后 7 天亮黄点，进入最后 3 天改亮红点。已用或过期的卡不再提示。 |
| 实心蓝灯、空心蓝圈 | 开启重置预告后，未读的公开消息亮实心蓝灯。左面板连续显示这条消息至少 1 秒或打开原帖后，变为空心蓝圈。消息失效后消失。 |

任务运行不会让左侧额度跟着呼吸。新卡、进入 7 天或 3 天提醒期、收到新预告时，左面板收起且动效开启的情况下会轻闪三次。卡片和消息同时出现时，卡片点在上、蓝灯在下。关闭系统通知后仍可看到卡片小点。个人额度是否已重置，请以官方用量页为准。

### 右侧 · 运行、等待和未读

数字统计全部未结束的会话，包含等你处理的会话。每条只计一次，超过 99 显示 `99+`。**看数字颜色判断是否需要你，看外圈判断任务能否继续。**

| 数字、环或小点 | 含义 |
| --- | --- |
| 蓝色数字、蓝色转环 | 正在运行。数字和环在浅蓝与深蓝间同步呼吸，每轮 3.6 秒。蓝环每 1.8 秒转一圈，亮弧后接 7 段渐短的尾迹，首尾留白 1/16 圈。 |
| 橙色数字、静止橙环 | 所有未结束会话都停下等你输入或审批。点「待处理」定位。 |
| 橙色数字、蓝色转环 | 有待处理项，同时仍有工作在跑。单个会话边提问边执行时也会这样显示。答复回执有时会稍晚同步。 |
| 右上角金点 | Codex 侧边栏有未读会话。即使数字是蓝色或橙色，金点也会独立显示。 |
| 金色 `0` 和金点 | 当前空闲，还有未读。数字保持静止。 |
| 灰色 `0` | 当前空闲，未检测到未读。侧边栏标记不可用时不会点亮金灯。 |
| 灰色 `—` 或琥珀黄色 `—` | 灰色表示正在读取，黄色表示暂时无法获取会话状态。 |

橙色数字在出现新请求时快闪三次，之后每 4.8 秒呼吸一轮，5 分钟未处理再提醒一次。网页权限弹窗如果没有写入可识别的等待事件，数字可能仍是蓝色。

开启动效后，实心蓝灯和金灯每 3 秒呼吸一轮。新未读会话触发三圈金色光波，30 分钟内没有查看「最近」且仍未读时再提示一轮。打开列表只取消这次延迟提示，已读状态由 Codex 管理。

### 最近列表和动效开关

- 「最近」首屏最多 10 条，向下滚动查看其余会话。「待处理」和「未读」会依次定位，点具体标题才打开会话。续聊或任务中途追加消息时，刘海会结合桌面端的活动记录核对运行数。蓝色地球标记 SSH 会话，状态来自 Mac 上的索引和活动记录。刘海不会主动连接 SSH 服务器。
- 任务仍能继续时，点「忽略本次提问」可关闭这一条提醒。右键该会话可选「恢复提问提醒」。这个操作只影响刘海，不会代你回答问题。真正需要你输入才能继续的任务、待审批事项和新提问仍会提醒。
- 行内蓝环表示运行，橙色对话框或手掌表示等待输入或审批。标题旁的金点表示未读。灰色勾和方块分别表示完成和中断，**红色叹号表示整条会话失败**。
- 运行中的黄色「上条命令失败」只说明某一步没有成功。自该步结束起提示约 5 秒，新动作会提前替换它。旁边的计时是本轮总用时。
- 左面板顶部的星光按钮控制数字动效。关闭或启用系统「减少动态效果」后，运行时只显示静态蓝字，等待时保留橙字和橙环，混合状态保留橙字和静止的蓝色分段环。常驻指示点保留。星光按钮不改变通知和完成特效设置。右键点任一侧数字可临时隐藏 10 秒。

<details>
<summary>查看两侧的具体色值（sRGB）</summary>

| 元素 | 色值 |
| --- | --- |
| 普通额度数字、额度底环 | `#F5F7FB`、`#3C4044` |
| 薄荷绿、琥珀黄、珊瑚红 | `#65E3BE`、`#FFD080`、`#FF897D` |
| 蓝灯、灯芯和静态蓝字 | `#83BEFF`、`#D0E9FF`，静态蓝字同蓝灯 |
| 运行呼吸 | `#9EDBFF` ↔ `#1471E6` |
| 等待呼吸、静态橙色 | `#FFB553` ↔ `#DB5610`，静态 `#FF903C`，橙环不透明度 84% |
| 未读金色、灯芯 | `#FFC060`、`#FFF1B2` |
| 空闲和读取中的灰色 | `#989DAA` |

</details>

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

默认开启自动播放。同一轮回复最多触发一次特效，20 秒内的多次完成会合并播放。透明画面不拦截点击，工具遵循系统的「减少动态效果」设置。

对于 SSH 会话，刘海会在 Mac 上查找完成记录。桌面端没有写出直接记录时，刘海会核对同一轮的进度、后续建议和会话索引。短回复可能没有留下足够记录，尤其在桌面端关闭回合完成通知时，仍可能漏播。

## 提醒和隐私

全新安装时两项通知都**默认关闭**。需要提醒时再打开对应开关并允许通知。

- **重置卡**根据客户端返回的可用卡和到期时间，在运行期间按当地时间每天 10:10 和 14:10 核对，提前 7 天和 3 天安排本地提醒。工具不会自动兑换。
- **重置预告**只提醒未来可能发生的重置，预计时间一到，左侧蓝灯就会熄灭。未确认的未来线索标成「可能重置」。已经按下按钮、等待生效、确认完成等消息不再触发预告。
- **时间换算**以原帖发布时的美西日期理解“今天”和“明天”，具体钟点换算到 Mac 所在时区。只写“明天”时显示美西日期和「时间待定」，进入美西当天就撤下。
- **公开来源**约每 10 分钟查一次 [Codex Reset](https://codex-reset.com/)，每 30 分钟查一次 [Codex Radar](https://codexradar.com/)，核对 [Tibo 原帖](https://x.com/thsottiaux)。消息可能延迟或遗漏，个人额度请在[官方用量页](https://chatgpt.com/settings/usage)确认。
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
