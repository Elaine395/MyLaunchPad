# MyLaunchPad

一个使用 SwiftUI 和 AppKit 编写的 macOS 应用启动器，支持搜索、虚拟分类、嵌套文件夹和批量移动。需要 macOS 13 或更新版本，以及完整安装的 Xcode。

本项目是独立开发的非官方工具，与 Apple Inc. 无关联，也未获得其赞助、授权或认可。项目不会修改 Apple Launchpad 数据、Spotlight 索引或应用程序包。

## 从源码运行

仓库中的 Swift Package 位于 `MyLaunchPad/`。用 Xcode 打开 `MyLaunchPad/Package.swift`，选择 **MyLaunchPad / My Mac**，然后按 Command-R。

也可在仓库根目录运行：

```sh
swift run --package-path MyLaunchPad MyLaunchPad
```

## 测试和打包

```sh
swift test --package-path MyLaunchPad
bash MyLaunchPad/Scripts/package-app.sh
```

打包脚本生成 `MyLaunchPad/dist/MyLaunchPad.app` 和 `MyLaunchPad/dist/MyLaunchPad.zip`，仅包含构建机器对应的 CPU 架构，并使用本地 ad-hoc 签名。该流程不包含 Developer ID 签名或公证，不代表已经通过其他 Mac 的 Gatekeeper 验证。

完整功能、数据保存位置、限制和手动验证步骤见 [项目说明](MyLaunchPad/README.md)。

## 来源与第三方资源

- 源码由项目维护者在 OpenAI ChatGPT / Codex 辅助下开发和修改。该说明用于披露开发方式，不表示 OpenAI 对项目进行审核、提供担保或背书。
- 当前 `Package.swift` 未声明第三方软件包依赖；程序使用系统提供的 SwiftUI、AppKit 和 Foundation 框架。
- 应用图标由本项目的 [绘图脚本](MyLaunchPad/Scripts/make-icon.swift)生成，仓库中的预览位于 `MyLaunchPad/Packaging/AppIcon-preview.png`。图标没有使用 Apple 官方 Launchpad 图标文件。
- 界面通过系统 API 使用 SF Symbols；这些系统资源的权利归其各自权利人所有，并受 [Apple 的使用条款和限制](https://developer.apple.com/design/human-interface-guidelines/sf-symbols/)约束。它们不作为独立素材随本仓库分发，也不因本项目的 MIT 许可证获得重新授权。
- 运行时显示的其他应用图标来自用户本机安装的应用，不包含在源码仓库中；其商标和版权归各自权利人所有。
- Apple、macOS、Xcode 以及其他第三方名称和标志属于各自权利人。相关名称仅用于说明兼容性或功能，不表示关联或认可。本项目名称未经过商标清查，MIT 许可证不授予任何第三方商标权。

## 许可证

项目源码、文档和项目自制图标资源以 [MIT License](LICENSE) 发布。第三方系统框架、系统符号、其他应用图标及商标不在本项目授权范围内。重新分发本项目时，请保留许可证及版权声明。

## 仓库内容与本地数据

`.gitignore` 排除构建目录、导出的应用和 ZIP、Xcode 用户状态、签名材料、环境变量文件、日志，以及 `layout.json` 和 `app-index.json`。这些文件仍可保留在本机。

分类保存在 `~/Library/Application Support/MyLaunchPad/layout.json`，应用索引保存在同目录下的 `app-index.json`；它们可能包含应用清单、路径或个人分类，不应加入仓库。发布应用二进制时，可单独上传到 GitHub Releases，源码仓库中无需存放构建产物。
