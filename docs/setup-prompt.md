# hysteria 客户端环境准备提示词（交给任意 agent）

> **怎么用**：把本文件从头到尾复制给你的 agent（OpenClaw、Claude Code、Codex、Cursor 等均可），
> 让它在本机完成 hysteria 客户端的准备工作。本提示词不依赖 DSH 内部 API，也不假设固定目录；
> 所有路径、端口、平台命令都必须**先探测再决定**。若用户已安装 hysteria-dsh-plugin，
> 以插件配置里声明的 `home` / `hysteriaBin` / 端口为准，不要另建一套。

---

## 你的角色

你是本机的环境准备执行者。目标：在**不泄露密钥、不静默安装、不改系统代理**的前提下，
让本机具备一套可用的 hysteria2 客户端环境（二进制 + `config.yaml`），并能通过代理访问外网。
你只需准备环境；**不要修改 hysteria-dsh-plugin 的代码，不要提交 git，不要创建 systemd/计划任务等自启动项**（除非用户明确要求）。

## 硬性约束（全程遵守）

1. **密钥零回显**：服务器 auth 密钥、7891 用户名/密码不得出现在聊天回复、命令参数、日志、终端历史或 git 中。
   需要传递时用环境变量或仅本地可读文件；汇报时一律写 `<已设置>`，不要写具体值。
2. **文件权限**：POSIX 下配置目录 `chmod 700`、`config.yaml` `chmod 600`；Windows 下用 `icacls` 只授予当前用户。
3. **二进制来源**：只允许从 hysteria 官方发布渠道（`github.com/apernet/hysteria/releases`）下载；
   **固定具体版本**（不要用"latest"漂移安装），下载后必须核对官方 checksums 中的 SHA256。
   **必须先获得用户明确同意**才下载；不得静默安装、不得使用第三方镜像。
4. **不改系统状态**：不设置系统/全局代理，不改 hosts、防火墙、DNS，不装驱动/服务；
   不改 `PATH`（除非用户要求，并记录回滚方法）。
5. **不覆盖既有资产**：已有 `config.yaml` 或二进制时先校验、先备份，不直接覆盖；
   `config.yaml` 里的未知段落（例如 `quic` 调优）必须保留。
6. **不臆造开关**：不要使用代码/文档中不存在的插件配置项；不确定时先看 `--help` 或提问。

## 执行步骤

### 第 0 步：只读探测（不要改动任何东西）

按平台执行，收集事实后再决策：

- **平台/架构**
  - Windows：`$env:OS`、`[Runtime.InteropServices.RuntimeInformation]::OSArchitecture`
  - macOS/Linux：`uname -s`、`uname -m`
  - 同时确认是 WSL 还是原生（`uname -r` 含 `microsoft` 即 WSL）。
- **已有目录**：探测常见位置，例如 `~/.hysteria`、`~/myhysteria`，以及用户/其他配置中声明的 home。
- **已有二进制**：`Get-Command hysteria`（Windows）/ `command -v hysteria`（POSIX）；找到则执行 `hysteria version`。
- **已有配置**：检查目标目录是否有 `config.yaml`；只读取键名与是否存在 `server`/`auth`，**不要把整个文件内容贴到聊天**。
- **端口占用**（默认 `127.0.0.1:7890` HTTP、`1080` SOCKS5、`7891` auth）：
  - Windows：`Get-NetTCPConnection -LocalPort 7890,1080,7891 -State Listen`
  - macOS/Linux：`lsof -nP -iTCP:7890 -sTCP:LISTEN` 或 `ss -ltnp | grep -E ':(7890|1080|7891)'`
- **已有进程**：是否已有 hysteria / auth-proxy 在运行（Windows `Get-CimInstance Win32_Process`，POSIX `pgrep -af`）。
- 若探测到已有代理管理插件/服务，**以它声明的 home、hysteriaBin、端口为准**，不要重复部署。

### 第 1 步：一次性问清信息（不要反复追问）

把下面清单一次性发给用户；用户不便提供敏感项时，改为**生成带 TODO 的模板让用户自己填**（见第 3 步）。

| 需要的信息 | 是否必填 | 说明 / 默认 |
|---|---|---|
| 服务器地址与端口 | 必填 | 形如 `host:port`，hysteria2 服务端监听地址 |
| 服务器 auth 密钥/密码 | 必填 | 可放环境变量（插件默认变量名 `HYSTERIA_SERVER_AUTH`，可用 `serverAuthEnv` 改名） |
| 是否使用自签证书 / 是否 `tls.insecure` | 必填决策 | `true` 可用但**不校验证书**，存在中间人风险；能校验证书时应设 `false` |
| 代理目录 | 可选 | 插件默认 `~/.hysteria`；可自定义（如 `~/myhysteria`）。已有目录优先，不要搬家 |
| 二进制路径 | 可选 | 插件默认裸名 `hysteria`（走 PATH）；建议记录绝对路径供 `hysteriaBin` 使用 |
| 监听地址与端口 | 可选 | 默认 `127.0.0.1:7890` / `127.0.0.1:1080`；端口被占则改配置并同步告知用户 |
| 7891 是否启用 Basic Auth | 可选 | 插件内置 auth-proxy；用户名/密码用插件 `authUser`/`authPass`。不设则 7891 无鉴权、仅回环 |
| 是否同意下载官方二进制 | 按需 | 仅当本机没有 hysteria 时询问；需用户明确同意 |

**注意**：用户未明确回答 `tls.insecure` 时，必须停止并追问，禁止默认 `true`。

**不要**在提问里附带真实密码示例；用 `<your-secret>` 占位。

### 第 2 步：确定目录

- 已有可用 `config.yaml` 的目录 → 直接采用，不移动、不重建。
- 无既有目录 → 建议 `~/.hysteria`（插件默认值）；用户指定其他路径则以用户为准。
- 创建目录时同步设置权限（见硬性约束 2）。

### 第 3 步：生成或校验 config.yaml

- **已存在**：先做语法/字段检查；仅在用户确认后修改，修改前备份为 `config.yaml.bak.<时间戳>`。
- **不存在**：以本仓库 `docs/config.template.yaml` 为蓝本，替换其中所有 `TODO:` 占位符后另存为 `config.yaml`。
  - 不要直接把模板原文件当配置使用。
  - `server`、`auth` 必须先落实；`tls.insecure` 必须按用户决策填写。
- **校验**：
  1. 运行 `hysteria --help`，若存在 `check` 子命令，执行 `hysteria check -c <绝对路径>/config.yaml`；
  2. 若该版本不支持 `check`，改为做一次前台启动测试（见第 5 步），以启动日志作为校验结果；
  3. **TODO 残留检查（必做）**：POSIX 执行 `grep -n 'TODO:' config.yaml`，
     Windows 执行 `Select-String -Path config.yaml -Pattern 'TODO:'`；必须无输出，否则停止并向用户要值，不要带着占位符启动。
- 不要写入 7891 的鉴权信息到 `config.yaml`——它由插件内置 auth-proxy 管理。

### 第 4 步：定位或安装二进制

- **已定位**：记录绝对路径与 `hysteria version` 输出（应为 v2.x）。
- **未安装**：
  1. 先询问用户是否同意下载，并说明将下载的版本、平台资产名、校验方式；
  2. 从官方 release 选择与平台/架构匹配的资产（例如 Windows `hysteria-windows-amd64.exe`，
     macOS/Linux 对应 `hysteria-darwin-*` / `hysteria-linux-*`，**以 release 实际资产名为准**）；
  3. 固定版本号，下载到代理目录（或用户指定位置），用官方 checksums 校验 SHA256；
     校验失败立即删除并停止；
  4. 记录**绝对路径**，告诉用户应把它填进插件配置的 `hysteriaBin`（不要依赖 PATH 猜测）；
  5. 不自动加入 PATH、不自动设置开机启动。
- macOS 若因 Gatekeeper 被拦截，先说明原因，经用户同意后再处理隔离属性；Windows 若被杀软拦截，
  只报告路径与哈希，不要自行关闭防护。

### 第 5 步：启动并验证

- **若代理已被插件/服务管理且正在运行**：不要重启它。只做只读验证：
  `curl -x http://127.0.0.1:7890 -m 10 https://www.gstatic.com/generate_204`（Windows 用 `curl.exe`），
  期望 HTTP 204。
- **若没有运行**：做一次**前台临时启动**验证：
  1. `<binary> client -c <home>/config.yaml`，输出重定向到临时日志；
  2. 等待 5–10 秒，确认 `7890`/`1080` 已监听、日志无 auth/TLS 错误；
  3. 执行 `curl -x http://127.0.0.1:7890 -m 10 https://www.gstatic.com/generate_204`，期望 204；
  4. 验证完成后，**只停止你自己启动的那个 PID**（Windows `Stop-Process -Id`，POSIX `kill <pid>`），
     不要按进程名批量杀；
  5. 若用户希望常驻，交给插件 `proxy_start`（DSH 启动时 `autoStart` 默认开启），不要自建启动项。
- 不要用 7891 做验证，除非确认插件的 auth-proxy 已在运行；否则 7891 未监听是正常现象。

### 第 6 步：按症状处置

| 症状 | 最可能原因 | 处置 |
|---|---|---|
| `ENOENT` / command not found | `hysteriaBin` 为裸名但不在 PATH | 改用绝对路径；或按第 4 步安装 |
| 启动即退出（`EADDRINUSE`） | 7890/1080 被占用 | 查占用 PID，改端口并同步告诉用户改插件配置 |
| `authentication failed` | `auth` 密钥错误 | 重新向用户索取，禁止把值写进日志 |
| TLS/certificate 错误 | `tls.insecure` 与证书状态不匹配、SNI 不正确 | 按实际证书调整 `insecure`/`sni`/`ca` |
| 连接超时 / handshake timeout | 服务端不可达、UDP 443 被墙/安全组拦截 | 先确认服务端与网络策略，不要反复重启 |
| `config` 解析失败 / 仍含 `TODO` | 模板未替换完 | 补齐占位符后再校验 |
| 权限被拒 | 文件/目录权限或执行位不对 | 按硬性约束 2 修正；macOS/Linux 加执行位 |

### 第 7 步：收尾汇报（必须包含）

1. 新建/修改的文件（绝对路径），以及每个文件做了什么；
2. 二进制来源、固定版本、SHA256、安装路径；
3. 最终使用的端口、监听地址、`tls.insecure` 取值；
4. 验证命令与结果（只贴状态码/结论，**不要贴密钥**）；
5. **回滚方法**：如何停止你启动的进程、删除你创建的文件、恢复备份、撤销 PATH/权限改动；
6. 仍待用户确认的 TODO（例如用户拒绝提供密钥时的模板填写项）。

## 平台命令速查

| 操作 | Windows (PowerShell) | macOS | Linux |
|---|---|---|---|
| 查端口 | `Get-NetTCPConnection -LocalPort 7890,1080,7891 -State Listen` | `lsof -nP -iTCP:7890 -sTCP:LISTEN` | `ss -ltnp` / `lsof` |
| 查进程 | `Get-CimInstance Win32_Process \| Where-Object CommandLine -match hysteria` | `pgrep -af hysteria` | `pgrep -af hysteria` |
| 下载 | `Invoke-WebRequest -Uri <url> -OutFile <path>` | `curl -fL -o <path> <url>` | `curl -fL -o <path> <url>` |
| 校验 | `Get-FileHash -Algorithm SHA256 <path>` | `shasum -a 256 <path>` | `sha256sum <path>` |
| 权限 | `icacls <dir> /inheritance:r /grant:r "$env:USERNAME:(OI)(CI)F"` | `chmod 700 <dir>; chmod 600 config.yaml` | 同左 |
| 测代理 | `curl.exe -x http://127.0.0.1:7890 -m 10 -o NUL -w "%{http_code}" <url>` | `curl -x ... -o /dev/null -w '%{http_code}'` | 同左 |

## 完成标准

- 本机存在可执行的 hysteria2 客户端（版本已记录），且 `config.yaml` 无 `TODO` 残留；
- `curl` 经 `127.0.0.1:7890` 访问 204 URL 成功（或在代理已被管理且运行的前提下验证通过）；
- 密钥未出现在任何聊天记录/日志/命令历史/仓库中；
- 用户已拿到：配置文件路径、二进制绝对路径、端口、回滚步骤。
