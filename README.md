# Claude Desktop Bootstrap

一次性预装 Claude Desktop 的 Claude Code 本地运行组件，处理首次进入 Code / Developer 工作区时的大文件下载中断和代理超时。

它从 Anthropic 官方更新源读取当前 Claude Desktop 对应的 Claude Code 版本，下载对应平台的组件，校验官方清单中的大小和 SHA-256，再写入 Claude Desktop 的标准缓存目录。成功后默认删除启动脚本自身。

## 支持范围

| 平台 | 文件 | 状态 |
| --- | --- | --- |
| macOS Intel | `scripts/bootstrap-macos.command` | 支持 |
| macOS Apple Silicon | `scripts/bootstrap-macos.command` | 支持 |
| Windows x64 / ARM64 | `scripts/bootstrap-windows.ps1` | 支持，需要 `zstd.exe` 在 PATH |
| Linux x64 / ARM64 | `scripts/bootstrap-linux.sh` | 实验性，需要 Claude Desktop 版本和 `zstd` |

Linux 发行版是否提供 Claude Desktop 由官方发布情况决定。工具不能替代官方桌面端安装包。

## 使用

### macOS

双击 `scripts/bootstrap-macos.command`。需要保留脚本进行排错时，在终端运行：

```sh
./scripts/bootstrap-macos.command --keep
```

### Windows

在 PowerShell 中运行：

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\scripts\bootstrap-windows.ps1
```

### Linux

```sh
chmod +x scripts/bootstrap-linux.sh
CLAUDE_DESKTOP_VERSION=19.39161.4 ./scripts/bootstrap-linux.sh
```

## 安全边界

- 只访问 `downloads.claude.ai`。
- 不保存 API Key、密码或账号凭据。
- 不伪造登录，不绕过 Anthropic 的账号、订阅、组织权限或服务端认证。
- 解决的是本地组件下载和安装失败。Claude Desktop 仍然需要符合官方条件的账号会话。

## Release

Release 会包含各平台脚本包。脚本不捆绑 Claude Code 二进制；每台机器运行时从官方源下载并校验当前版本，以避免发布过期的大文件和重复分发官方组件。
