# ADHDHelper
Help people concentrate

## 静默专注 · QuietFocus 0.5

一款在 Mac 菜单栏运行的专注辅助工具。开始前可以写下目标和第一步，工作时只在持续偏离目标时显示提示。遇到临时任务，可以暂停原任务，之后接着做。

- 专注引导和数字小游戏都可以跳过。
- 提醒无声，不抢键盘焦点。连续投入满 30 分钟后，等到停下来再鼓励。
- 桌面模式可以单独使用。摄像头和窗口标题匹配均可选，所有分析在本机完成。
- 暂停会停止观察和计时。回顾记录保存在本机，可随时删除。

### 在 macOS 上运行

需要 Xcode 命令行工具。在仓库根目录执行以下命令。

```bash
cd QuietFocus
bash build.sh
open build/静默专注.app
```

点菜单栏的「静」开始。启动应用不会自动开启观察。

[使用说明与隐私边界](QuietFocus/README.md) · [源码和测试](QuietFocus/) · [MIT 许可证](LICENSE)
