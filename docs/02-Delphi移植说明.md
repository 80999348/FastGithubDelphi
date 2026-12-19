# FastGithub → Delphi 移植说明

## 1 移植策略

原项目依赖三样 Delphi 生态里没有的东西：**WinDivert 驱动**、**Kestrel + YARP**、**.NET 的 X509/SNI 中间人**。
逐一绑定代价过高（且驱动级代码易被安全软件拦截），因此按"**保留价值、替换手段**"的原则移植：

| 原实现手段 | Delphi 版手段 | 效果 |
|---|---|---|
| WinDivert 劫持 DNS，返回 127.0.0.1 | **直接改写 hosts**（写入最快 IP）+ `DnsFlushResolverCache` | 浏览器/git 直接命中最快 IP，无需驱动 |
| WinDivert 重定向 80/443/22/9418 | **系统代理**（`127.0.0.1:38457`）+ 本地正向代理 | 覆盖 HTTP/HTTPS 工具链 |
| Kestrel + YARP 反向代理 | Indy `TIdTCPServer` 手写正向代理（CONNECT 隧道 + 绝对 URI） | 功能等价 |
| TLS 中间人 + 自签 CA | **不做 MITM**，隧道透传（客户端自带 SNI 与证书校验） | 无需安装 CA，兼容性更好 |
| WPF + UDP 日志 + 流量曲线 | VCL 主窗体 + 日志面板 + 托盘 | 界面等价，未做流量统计 |

保留并完整移植的核心算法：**域名通配匹配、DNS 双栈解析、多 DNS 回退与可用性探测、TTL 缓存、并行 TCP 测速选最快 IP**。

## 2 模块映射表

| 原 C# 文件 | Delphi 单元 | 说明 |
|---|---|---|
| `Configuration/DomainPattern.cs` | `uConfig.TDomainPattern` | `*` 匹配除 `.` 外任意字符 |
| `Configuration/FastGithubConfig.cs` | `uConfig.TFastGithubConfig` | 域名匹配 + 代理域名表 + hosts 域名表 |
| `Configuration/GlobalListener.cs` | `uHosts` / `uConfig` | 端口探测未移植（Delphi 版端口固定可配） |
| `DomainResolve/DnsClient.cs` | `uDns` | 手写 DNS 报文；53 端口优先 TCP，回退 UDP |
| `DomainResolve/DomainResolver.cs` | `uResolver.TResolver` | 多 DNS 顺序尝试 + TTL 缓存 + 服务器可用性缓存 |
| `DomainResolve/IPAddressService.cs` | `uResolver.TResolver.ResolveSorted` + `TMeasureThread` | 并行测速、按时延升序 |
| `DomainResolve/PersistenceService.cs` | 未移植 | 原用于持久化 DNS 节点列表 |
| `PacketIntercept/Dns/HostsConflictSolver.cs` | `uHosts.CommentConflicts` | 注释掉冲突行 |
| —（原项目无此功能） | `uHosts.ApplyHosts` / `RestoreHosts` | 新增：hosts 区块写入、备份、恢复 |
| `HttpServer/TcpMiddlewares/HttpProxyMiddleware.cs` | `uProxy.ServerExecute` | 解析请求行、区分 CONNECT / 绝对 URI |
| `HttpServer/TcpMiddlewares/TunnelMiddleware.cs` | `uProxy.ConnectUpstream` + `Relay` | 域名 → 最快 IP，双向数据泵 |
| `HttpServer/HttpMiddlewares/HttpProxyPacMiddleware.cs` | 未移植（用系统代理替代） | 可扩展为 PAC 输出 |
| `HttpServer/Certs/*` | 未移植 | 不做 MITM |
| `FlowAnalyze/*` | 未移植 | 仅保留转发计数 |
| `UI/MainWindow.xaml(.cs)` | `uMain.pas` + `uMain.dfm` | 列表/日志/托盘/按钮 |
| `FastGithub/AppHostedService.cs`（设置系统代理提示） | `uSystem` | 注册表 + `InternetSetOption` 刷新 |

## 3 单元清单

| 文件 | 行数级别 | 职责 |
|---|---|---|
| `src/uTypes.pas` | 小 | 公共类型（`TResolvedIP`、`TDnsResult`、`TLogProc`）与常量（TTL 区间、超时、hosts 标记） |
| `src/uConfig.pas` | 中 | `fastgithub.ini` 读写、域名通配匹配、默认代理域名与 hosts 域名表 |
| `src/uDns.pas` | 大 | DNS 报文构造/解析、UDP/TCP 查询、IPv6 文本化、DNS 服务器连通性探测 |
| `src/uResolver.pas` | 中 | DNS 缓存、服务器可用性缓存、并行测速（WinSock 非阻塞 connect + select） |
| `src/uHosts.pas` | 中 | hosts 路径/备份/写入/恢复/冲突注释、`DnsFlushResolverCache`、管理员判断 |
| `src/uSystem.pas` | 小 | 系统代理开关（注册表 + WinINet 刷新）、打开文件 |
| `src/uProxy.pas` | 大 | Indy 正向代理：请求解析、上游连接（最快 IP）、双向转发线程 |
| `src/uMain.pas` / `.dfm` | 大 | 主窗体：域名列表、日志、开始/停止/测速/Hosts/系统代理、托盘最小化 |
| `src/FastGithubDelphi.dpr` | 小 | 程序入口 |

## 4 编译

源码为 **UTF-8 with BOM**（Delphi 依据 BOM 判定编码，缺失会把中文按 ANSI 解析而出现乱码），请勿另存为无 BOM。

```bat
:: 命令行（示例为 RAD Studio 37.0 / Delphi 13）
set DCC="C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc32.exe"
cd FastGithubDelphi\src
%DCC% FastGithubDelphi.dpr
```

或直接用 RAD Studio 打开 `src\FastGithubDelphi.dpr` 编译。依赖仅为 **VCL + Indy**（随 IDE 自带），无第三方库。

自测程序（`tests\`，各自独立编译）：

```bat
cd FastGithubDelphi\tests
%DCC% -U..\src TestResolver.dpr   :: DNS 解析 + 测速
%DCC% -U..\src TestProxy.dpr      :: 代理（CONNECT / 绝对 URI）
%DCC% -U..\src TestHosts.dpr      :: hosts 写入/恢复（用临时文件，不动系统 hosts）
%DCC% TestForm.dpr                :: 窗体冒烟测试
%DCC% TestShot.dpr                :: 界面截图
```

## 5 使用说明

1. 以**管理员身份**运行 `FastGithubDelphi.exe`（写 hosts 需要）；
2. 启动后自动对 hosts 域名表做一次解析测速，列表显示"最快 IP / 时延 / 全部候选"；
3. 两种生效方式，可任选其一或同时使用：
   - **写入 Hosts**：把最快 IP 写进 `%SystemRoot%\System32\drivers\etc\hosts`（带区块标记，可一键恢复）；
   - **开始加速**：启动本地代理 `127.0.0.1:38457` 并设置系统代理，HTTPS 走隧道（无需装证书）；
4. **恢复 Hosts** 从 `hosts.fastgithub.bak` 还原并删除备份；**系统代理**按钮可手动开关。

### 配置文件 `fastgithub.ini`（首次运行自动生成，与 exe 同目录）

```ini
[General]
HttpProxyPort=38457        ; 本地代理端口
UseHosts=1                 ; 启动时是否同时写 hosts
SetSystemProxy=1           ; 是否自动设置系统代理
EnableIPv6=0               ; 是否同时解析 AAAA（国内 IPv6 常不可达，默认关）
DnsServers=8.8.8.8,119.29.29.29,114.114.114.114

[ProxyDomains]             ; 走"最快 IP"的通配域名（* 不跨点）
P001=github.com
P002=*.github.com
...

[HostsDomains]             ; 写入 hosts 的具体域名（hosts 不支持通配）
H001=github.com
H002=api.github.com
...
```

## 6 验证记录（本机实测）

| 项目 | 方法 | 结果 |
|---|---|---|
| DNS 解析 | `TestResolver.exe raw.githubusercontent.com` | 返回 `185.199.108.133 / .109 / .110 / .111`，TTL 600 |
| 多 DNS 回退 | 日志 | 8.8.8.8 探测不通被跳过，改用 119.29.29.29 / 114.114.114.114 |
| 测速排序 | `TestResolver.exe objects.githubusercontent.com` | 4 个 IP 按时延升序，取首个为最快 |
| 代理 CONNECT | `curl -x http://127.0.0.1:38457 https://github.com/` | **HTTP 200**，1.0s（含 TLS 握手） |
| 代理绝对 URI | `curl -x http://127.0.0.1:38457 http://github.com/` | **HTTP 301**（GitHub 正常重定向到 https） |
| hosts 幂等 | `TestHosts.exe` | 冲突行被注释；重复写入不重复追加；恢复后与原文一致；备份被删除 |
| 界面 | `TestForm.exe` / `TestShot.exe` | 13 个域名全部回填 IP 与时延，中文显示正常，按钮状态随代理启停变化 |

> 实测中发现并修正的三个坑（移植时值得记录）：
> 1. **测速第一版跑出来全是 0ms**，连不可达地址都"连通"。逐层排查后确认：Indy 的 `ConnectTimeout` 其实是可靠的（1.5s 准时抛 `EIdConnectTimeout`），问题出在自己写的非阻塞 `connect`——`FIONBIO` 常量超出 `Longint` 范围时编译器只给 W1012 告警并继续编译，`ioctlsocket` 的 `cmd` 值被破坏、非阻塞设置没生效。改成 `ioctlsocket(S, Longint(FIONBIO), NonBlock)` 后，实测拿到 99~164ms 的真实时延、不可达地址正确返回 -1。**教训：当所有测量值异常一致时，先怀疑测量工具本身。**
> 2. 本机 **UDP 53 被拦截**，若先发 UDP 再回退 TCP 会白白等 2.5s → 与 C# 原实现保持一致，**53 端口优先 TCP**，失败再退 UDP，首次请求耗时从 8.4s 降到 1.0s。
> 3. Delphi 13 的 RTL/DFM 与记忆中的老版本有差异：`Winsock2.connect` 第二参是 `var name: TSockAddr`（不是指针）、`FD_SET`/`FD_ZERO` 是宏不能直接调用、`TTrayIcon.ShowBalloonHint` 无参、气球图标枚举是 `bfInfo` 而非 `btbInfo`、`TListView.FullRowSelect` 不存在。以 RTL 源码为准。

## 7 已知限制

- 不做 TLS 中间人，因此**无法改写 SNI/目的地**：原项目 `Destination`（如 `fonts.googleapis.com → fonts.geekzu.org`）与 `TlsSni=false` 这类策略不支持；
- 无 WinDivert 劫持，**SSH(22)/git 协议(9418)** 不会被自动接管，需要显式配置 `ProxyCommand` 或改用 hosts + 直连；
- hosts 方案对**浏览器 DNS 缓存**敏感，切换 IP 后需重启浏览器或等缓存过期（程序已调用 `DnsFlushResolverCache`）；
- 测速仅支持 IPv4（IPv6 地址直接标记不可用）；
- 无流量统计、无开机自启/服务化（原项目 `fastgithub start/stop`）。

## 8 可扩展方向

1. 绑定 `WinDivert.dll`（`LoadLibrary` + `GetProcAddress` 即可，无需导入库），实现 DNS 劫持与端口重定向，达到与原项目一致的"零配置透明加速"；
2. 输出 PAC 脚本（复用 `IsProxyDomain`），让系统代理只对加速域名生效；
3. 服务化（`SERVICE_TABLE_ENTRY`）+ 托盘进程分离，对应原项目 `start/stop`；
4. 用 `SslStream`/OpenSSL 绑定做 MITM，补上 `Destination` 改写能力。
