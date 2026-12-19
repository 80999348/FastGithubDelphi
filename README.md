# FastGithub Delphi 版

原 C# 项目 `FastGithub`（GitHub 访问加速）的 Object Pascal / VCL 重写版。
只依赖 **VCL + Indy**（RAD Studio 自带），无需 .NET、无需 WinDivert 驱动、无需安装证书。

## 功能

- **纯净 DNS 解析**：A/AAAA 报文自行编解码，多 DNS 服务器回退（53 端口优先 TCP，与 C# 原实现一致）
- **最快 IP 选择**：对所有候选 IP 并行 TCP 测速（WinSock 非阻塞 connect），按时延升序取最快
- **Hosts 加速**：把最快 IP 写入 `hosts`（区块标记 + 自动备份 + 一键恢复 + 冲突行注释 + 刷新 DNS 缓存）
- **本地正向代理**：`127.0.0.1:38457`，支持 `CONNECT` 隧道与绝对 URI 转发，加速域名自动替换为最快 IP
- **系统代理**：一键开关（注册表 + WinINet 刷新），界面可看时延、候选 IP、运行日志，支持托盘最小化

## 目录

```
FastGithubDelphi/
├─ src/                 主程序源码（dpr + 8 个单元 + dfm）
│   └─ FastGithubDelphi.exe   已编译好的 Win32 版本
├─ tests/               自测程序（DNS / 代理 / hosts / 窗体 / 截图）
└─ docs/
    ├─ 01-源码分析报告.md     原 C# 项目架构与算法分析
    ├─ 02-Delphi移植说明.md   映射表、编译、使用、验证记录、限制
    └─ screenshot.png        运行界面
```

## 快速开始

1. 右键 `src\FastGithubDelphi.exe` → **以管理员身份运行**（写 hosts 需要）
2. 程序启动后自动测速，列表显示每个域名的最快 IP 与时延
3. 点 **写入 Hosts** 或 **开始加速**（后者启动本地代理并设置系统代理）
4. 需要还原时点 **恢复 Hosts**

首次运行会在 exe 同目录生成 `fastgithub.ini`，可自行增删域名、改端口、改 DNS。

## 编译

用 RAD Studio 打开 `src\FastGithubDelphi.dpr`，或命令行：

```bat
cd src
"C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc32.exe" FastGithubDelphi.dpr
```

源码为 UTF-8 with BOM，请保持该编码（否则中文会乱码）。

## 与原项目的差异

| | 原版 | Delphi 版 |
|---|---|---|
| 流量接管 | WinDivert 驱动劫持 DNS + 重定向 80/443/22/9418 | hosts 改写 + 系统代理（无需驱动） |
| HTTPS | TLS 中间人，需安装自签 CA | 隧道透传，无需装证书 |
| 目的地改写（Destination） | 支持 | 不支持 |
| 依赖 | .NET 8、WinDivert、dnscrypt-proxy | 无（单 exe） |

详见 `docs/02-Delphi移植说明.md`。

## 说明

本项目仅用于改善 GitHub 的访问速度，不具备"翻墙"能力；请遵守当地法律法规。
