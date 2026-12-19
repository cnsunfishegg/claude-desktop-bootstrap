# Claude Desktop 一次性初始化工具

这个工具预装 Claude Desktop 的 Claude Code 本地运行组件。它用于处理首次使用 Code 工作区时下载中断、代理超时和大文件下载失败。

它会读取本机 Claude Desktop 版本，从 Anthropic 官方更新源找到匹配的 Claude Code 版本，再按 CPU 架构下载对应组件。下载支持断点续传，解压后会校验官方清单中的二进制大小和 SHA-256。系统没有 zstd 时，如果已安装 Homebrew，工具会尝试安装 zstd。

## 使用

1. 先安装官方 Claude Desktop，并确保应用位于 `/Applications/Claude.app`。
2. 双击 `claude-desktop-bootstrap.command`。
3. 等待终端显示“初始化完成”。
4. 重新打开 Claude Desktop，再进入 Code 工作区。

工具默认成功后删除自身。需要检查日志或重复运行时，在终端执行：

```sh
./claude-desktop-bootstrap.command --keep
```

## 安全边界

- 下载地址固定为 `downloads.claude.ai`。
- 组件清单中的文件大小和 SHA-256 会校验。
- 工具只写入 Claude Desktop 的本机组件目录。
- 工具不保存 API Key，不修改账号凭据。
- 工具不伪造登录，不绕过 Claude 账号、订阅或组织权限。
- Code 工作区仍然受 Claude Desktop 的账号状态和服务端权限控制。

这个工具解决的是首次下载和本地安装失败。它不能让没有 Claude 账号、订阅或组织权限的用户直接使用官方 Code 工作区。
