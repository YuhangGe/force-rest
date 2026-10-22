# ForceRest

> 适用于 osx 的强制休息软件

适用于 mac osx 的强制休息 app，休息模式下仍可以看到主屏幕内容，基本不影响开会；但会禁用任何鼠标或键盘事件，除了强制关电源别无它法，真正的强制休息，简单霸道。

当前休息模式为：每小时第 57 分钟休息 3 分钟，第 28 分钟休息 2 分钟，第 15、45 分钟各休息 30 秒，一个小时内共休息 6 分钟。

休息开始时所有屏幕默认显示黑色遮罩，主屏幕显示休息倒计时。按 `Esc` 可取消本次休息的黑色遮罩，恢复透出屏幕内容；倒计时和鼠标、键盘输入限制继续生效。下一次休息会重新启用黑色遮罩。

## 开发

使用 Xcode 27.1（Swift 6.4 编译器、Swift 6 语言模式），支持 macOS 12 及以上版本。
工程使用现代 Xcode 文件夹同步格式，`ForceRest/` 中的 Swift 文件会自动加入构建。

打开 `ForceRest.xcodeproj`，选择 `ForceRest`，按 `Cmd+B` 构建。也可运行：

```sh
xcodebuild -project ForceRest.xcodeproj -scheme ForceRest -configuration Debug CODE_SIGNING_ALLOWED=NO build
```

运行无需捕获真实屏幕的回归测试：

```sh
sh Tests/run.sh
```

调度按完整分钟时段去重，倒计时使用系统单调时钟，避免跨小时唤醒漏休息或计时器延迟造成时长累积。
屏幕捕获或绘图上下文获取失败时不会进入休息状态；获取上下文失败会立即释放已捕获的屏幕。

## 历史

* 2016年12月第一个 objc 版本。
* 2026年06月使用 claude + deepseek 重构为 swift 版本，并改进了个别细节。
