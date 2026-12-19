# Gemini Windows Isolated Launcher

在当前 Windows 桌面上用独立账户运行 Google Gemini 桌面版，给它指定单独的代理出口。无需虚拟机，也不用切换 Windows 用户。

如果你在日常浏览器里登录了多个 Google 账号，可以让 Gemini 使用本地标准账户 `GeminiUser` 的用户配置和代理设置。首次设置完成后，双击桌面的 **Gemini (GeminiUser)** 即可启动。日常账户的系统代理保持不变。

**隔离范围**

启动器通过 Windows `runas` 分开运行身份。两个账户仍共享桌面和本机网络，GeminiUser 也能访问 Windows 已授权给它的文件。只想让 Gemini 读取特定项目时，还需要检查目录权限。

## 快速开始

适用于 Windows 11 x64 和 Windows PowerShell 5.1。先准备一个可用的本地 HTTP 代理，默认地址为 `127.0.0.1:18081`。

1. [下载项目 ZIP](https://github.com/wisebearlu/gemini-windows-isolated-launcher/archive/refs/heads/main.zip) 并完整解压，或克隆本仓库。
2. 首次安装请从 [Google 官网](https://gemini.google/desktop/) 下载 `GeminiSetup.exe`，放在 `Start.cmd` 旁。若 GeminiUser 已安装 Gemini，可跳过这一步。
3. 用日常账户双击 [Start.cmd](Start.cmd)。首次安装或修复登录循环选 **1**，检查现有环境选 **2**。

## 菜单

| 菜单 | 功能 |
| --- | --- |
| 1 | 安装或修复。配置独立代理，启用代理解析以修复 OAuth 登录循环，创建桌面快捷方式。 |
| 2 | 检查运行身份、版本、用户代理、环境变量、代理解析开关和本地端口。 |
| 3 | 为 GeminiUser 添加出站防火墙限制，需管理员权限并输入 `YES` 确认。 |
| 4 | 移除本工具添加的防火墙规则。 |
| 5 | 恢复首次备份中的代理设置和 Gemini 代理解析开关。 |

## 首次安装

将工具放在只有可信用户能修改的位置。启动器会检查安装包是否具有 Google LLC 的有效数字签名。创建账户和修改防火墙时，Windows 会请求管理员授权。

1. 如果使用 Clash，在 `Gemini` 组中选好节点，参考 [Clash-example.yaml](Clash-example.yaml) 绑定独立端口。已有 `listeners` 时只追加列表项。启动器不会安装 Clash 或修改订阅。
2. 在菜单中选 **1**，输入端口或按回车使用 `18081`。新建账户的密码不过期，请设置独立的强密码。已有同名账户时，先确认它专用于 Gemini。
3. 首次运行 `runas` 时，按提示再次输入该账户的密码。输入时屏幕不会显示字符。保留两个命令窗口，按安装向导操作。如果安装器要求改用其他管理员账户运行，请先取消并核对。
4. 安装完成后，如果 Gemini 自动启动，请从系统托盘完全退出，再回到提示窗口按回车。
5. 双击桌面的 **Gemini (GeminiUser)**，自行完成 Google 登录。只在应用里授权需要的项目目录。

> **保存凭据的影响**
>
> 启动器使用 `runas /savecred`。Windows 保存凭据后，日常账户也能用这些凭据以 GeminiUser 身份启动其他程序。仅在自己控制的电脑上使用。启动器不把账户密码写入脚本或快捷方式。

菜单 **2** 只检查 GeminiUser 能否看到 `C:\Projects`，不会测试写入权限或更改项目目录权限。

## 修改范围与恢复

选 **1** 前请先退出 Gemini。启动器会设置 GeminiUser 的 Windows 固定代理和 `HTTP_PROXY`、`HTTPS_PROXY`、`ALL_PROXY`、`NO_PROXY`。该账户下其他遵循代理设置的程序也会受影响。重新启动程序后设置生效。

启动器还会在 GeminiUser 的 `%LOCALAPPDATA%\Google\Gemini\Config\sys_preferences.json` 中设置 `EnableProxyResolver` 为 `true`。这是针对[浏览器授权成功后桌面端返回登录页的社区解决方案](https://support.google.com/gemini/thread/481627442/)，不同版本的支持情况可能变化。

首次备份保存在 GeminiUser 的 `%LOCALAPPDATA%\GeminiSetupKit\Backup`。**备份可能包含原有代理信息，请勿上传或分享。**

选 **5** 会恢复首次备份的代理值和代理解析开关，保留后来添加的其他 JSON 设置。账户、保存的凭据、快捷方式和已安装的 Gemini 都会保留。防火墙限制需另选 **4** 撤销。

## 可选的防火墙限制

确认能正常登录后，先退出 GeminiUser 下的应用，再选 **3**。规则按账户标识阻止非回环出站连接，影响该账户的所有程序，包括局域网访问、安装器、更新和开发工具。

本机回环仍可用于 Clash 和浏览器登录回调，也能访问其他本地代理。规则不限制主账户、系统服务或虚拟机代发的请求，也不控制 Clash 内部的分流。如果需要固定出口，请检查策略组中是否有 `DIRECT`，并在订阅更新后重新核对。

### 验证网络限制

在日常账户的命令行中打开 GeminiUser 窗口。

```cmd
runas /profile /savecred /user:GeminiUser "cmd.exe"
```

先执行 `whoami` 确认身份。以下测试访问 `example.com`。**第一条命令尝试直连，若成功会向该站点暴露直连 IP。** 如使用自定义端口，请替换第二条命令中的端口。

```cmd
curl.exe -I --max-time 8 --noproxy "*" https://example.com/
curl.exe -I --max-time 8 --proxy http://127.0.0.1:18081 https://example.com/
```

启用限制后，预期第一条失败，第二条收到 HTTP 响应。单次失败也可能是网络故障，可对比规则启用前后的结果。菜单 2 检查本机端口是否可连接，无法确认实际出口。

## 常见问题

- **脚本被 Windows 阻止**。核实下载来源和脚本内容后，在 ZIP 文件属性中查看是否有“解除锁定”，再重新解压。无需永久降低执行策略。
- **点击登录后提示没有关联的应用**。在 GeminiUser 的 Windows 会话中设置默认 HTTPS 浏览器。
- **桌面快捷方式无法启动**。选 **2** 检查安装版本。启动器按 `%LOCALAPPDATA%\Google\Gemini\app-数字版本\Gemini.exe` 查找程序，安装布局变化后需重新核对。
- **浏览器授权成功，桌面端又要求登录**。先检查代理端口和策略组，再从托盘退出 Gemini，选 **1** 重新应用配置。

[Google 安装说明](https://support.google.com/gemini/answer/18263854) · [Mihomo 监听器配置](https://wiki.metacubex.one/config/inbound/listeners/) · [Windows 防火墙规则](https://learn.microsoft.com/powershell/module/netsecurity/new-netfirewallrule)
