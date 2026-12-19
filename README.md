# Gemini Windows 安装助手

在当前 Windows 桌面上，用独立的本地标准账户 `GeminiUser` 运行 Gemini。助手为这个账户配置代理，安装或修复 Gemini，并在日常账户的桌面创建启动快捷方式。

适用环境为 Windows 11 x64 和 Windows PowerShell 5.1。需要一个已经运行的本地 HTTP 代理，默认地址为 `127.0.0.1:18081`。

## 选择操作

用日常账户双击 [Start.cmd](Start.cmd)。如果 Gemini 已经能登录，选 **2** 检查即可。

| 菜单 | 功能 |
| --- | --- |
| 1 | 安装或修复。已有 GeminiUser 时沿用该账户，检测到已安装版本时跳过安装。 |
| 2 | 检查运行身份、版本、用户代理、环境变量、代理解析开关和本地端口。 |
| 3 | 为 GeminiUser 添加出站防火墙限制，需管理员权限并输入 `YES` 确认。 |
| 4 | 移除本工具添加的防火墙规则。 |
| 5 | 恢复首次备份中的代理设置和 Gemini 代理解析开关。 |

## 首次安装

1. 将整个工具目录放在只有可信用户能修改的位置。用日常账户运行，创建账户和修改防火墙时按提示批准 UAC。
2. 启动本地代理。如果使用 Clash，在 `Gemini` 组中选好节点，参考 [Clash-example.yaml](Clash-example.yaml) 绑定独立端口。已有 `listeners` 时只追加列表项。助手不会安装 Clash 或修改订阅。
3. 从 [Google 官网](https://gemini.google/desktop/) 下载 Windows 安装包，命名为 `GeminiSetup.exe`，放在 `Start.cmd` 旁。助手会检查安装包是否具有 Google LLC 的有效数字签名。
4. 双击 `Start.cmd`，选 **1**，输入端口或按回车使用 `18081`。首次创建的账户密码不过期，请设置独立的强密码。如果已有同名账户，请先确认它专用于 Gemini。
5. 首次运行 `runas` 时，按提示再次输入该账户的密码。输入时屏幕不会显示字符。保留两个命令窗口，按安装向导操作。如果安装器要求改用其他管理员账户运行，请先取消并核对。
6. 安装完成后，如果 Gemini 自动启动，请从系统托盘完全退出，再回到提示窗口按回车。
7. 双击桌面的 **Gemini (GeminiUser)**，自行完成 Google 登录。只在应用里授权需要的项目目录。

> **保存凭据的影响**  
> 助手使用 `runas /savecred`。Windows 保存凭据后，日常账户也能用这些凭据以 GeminiUser 身份启动其他程序。仅在自己控制的电脑上使用。助手不把账户密码写入脚本或快捷方式。

独立账户能访问哪些文件取决于 Windows 文件权限。助手不会修改项目目录的权限。菜单 2 只检查能否看到 `C:\Projects`，不会测试写入权限。

## 修改范围与恢复

选 **1** 前请先退出 Gemini。助手会设置 GeminiUser 的 Windows 固定代理和 `HTTP_PROXY`、`HTTPS_PROXY`、`ALL_PROXY`、`NO_PROXY`。该账户下其他遵循代理设置的程序也会受影响。重新启动程序后设置生效。

助手还会在 GeminiUser 的 `%LOCALAPPDATA%\Google\Gemini\Config\sys_preferences.json` 中设置 `EnableProxyResolver` 为 `true`。这是针对[浏览器授权成功后桌面端返回登录页的社区解决方案](https://support.google.com/gemini/thread/481627442/)，不同版本的支持情况可能变化。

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
- **桌面快捷方式无法启动**。选 **2** 检查安装版本。助手按 `%LOCALAPPDATA%\Google\Gemini\app-数字版本\Gemini.exe` 查找程序，安装布局变化后需重新核对。
- **浏览器授权成功，桌面端又要求登录**。先检查代理端口和策略组，再从托盘退出 Gemini，选 **1** 重新应用配置。

[Google 安装说明](https://support.google.com/gemini/answer/18263854) · [Mihomo 监听器配置](https://wiki.metacubex.one/config/inbound/listeners/) · [Windows 防火墙规则](https://learn.microsoft.com/powershell/module/netsecurity/new-netfirewallrule)
