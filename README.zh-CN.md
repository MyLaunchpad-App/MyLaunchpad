# MyLaunchpad

[English](README.md) | 简体中文

一个 macOS 原生应用启动工具，用 Swift 制作，带回经典的全屏图标墙。

> 软件界面目前只有简体中文。

https://github.com/user-attachments/assets/cf2dc942-dcbd-4117-8476-db094994ac82

![全屏图标墙](screenshots/home.jpg)

![打开文件夹](screenshots/folder.jpg)

![搜索应用](screenshots/search.jpg)

## 功能

- 全屏图标墙，背景是模糊的桌面壁纸
- 双指滑动、鼠标滚轮或方向键翻页
- 支持英文、中文和拼音搜索
- 拖动图标排序、跨页移动、创建文件夹
- 行数和列数可以调整
- 可以隐藏应用，不会删除应用
- 可从 Dock、屏幕角落或快捷键打开（默认：Control + Option + L）
- 可设置登录时自动打开
- 布局自动保存在自己的电脑里
- 不需要账号，不收集数据

## 兼容情况

| 系统 | 状态 |
|---|---|
| macOS 15.8.3，Apple 芯片 | 已测试 |
| macOS 27 | 已测试 |
| macOS 26 | 尚未测试 |
| Intel 芯片的 Mac | 支持制作，尚未测试 |

最低需要 macOS 15.0。

## 从源代码制作

开发时使用 Xcode 26.3。请先安装 Xcode，下载本项目，在项目文件夹中打开终端并运行：

    bash build.sh

做好的软件位于 `build/MyLaunchpad.app`。

## 已知限制

- 不显示未读消息的小红点
- 不支持捏合手势
- 不能在图标墙里卸载应用
- 导出布局功能尚未完整测试

## 许可证

[MIT](LICENSE)

这是一个独立项目，与苹果公司没有关联，也未获得苹果公司认可。
