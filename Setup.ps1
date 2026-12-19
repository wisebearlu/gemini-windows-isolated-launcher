# Windows PowerShell 5.1，主程序由平时使用的 Windows 用户运行。
param(
    [ValidateSet('Menu','Create','Configure','Restore','Block','Unblock','Check','Library')]
    [string]$Mode='Menu',
    [ValidateRange(1,65535)][int]$Port=18081,
    [string]$ExpectedSid=''
)
$ErrorActionPreference='Stop'
$account='GeminiUser'
$engine="$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$runas="$env:SystemRoot\System32\runas.exe"
$scriptFile=$PSCommandPath
$addr="127.0.0.1:$Port"
$inet='HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$variables=@('HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY')
$root=Join-Path $env:LOCALAPPDATA 'Google\Gemini'
$pref=Join-Path $root 'Config\sys_preferences.json'
$backup=Join-Path $env:LOCALAPPDATA 'GeminiSetupKit\Backup'
$desktopLink=$null
if($Mode -eq 'Menu'){$desktopLink=Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'Gemini (GeminiUser).lnk'}

function Get-KitAccount {
    $u=Get-LocalUser -Name $account -ErrorAction SilentlyContinue
    if(!$u){throw '找不到 GeminiUser，请先创建账户。'}
    if(!$u.Enabled){throw 'GeminiUser 已停用。'}
    if($ExpectedSid -and $u.SID.Value -ne $ExpectedSid){throw '账户标识已改变，已停止。'}
    if(Get-LocalGroupMember -SID 'S-1-5-32-544' | Where-Object {$_.SID.Value -eq $u.SID.Value}){
        throw 'GeminiUser 是管理员，请使用标准账户。'
    }
    return $u
}
function Invoke-KitAdmin([string]$action,[string]$sid='') {
    $argsLine='-NoProfile -ExecutionPolicy RemoteSigned -File "'+$scriptFile+'" -Mode '+$action
    if($sid){$argsLine+=' -ExpectedSid '+$sid}
    $proc=Start-Process -FilePath $engine -Verb RunAs -ArgumentList $argsLine -Wait -PassThru
    if($proc.ExitCode -ne 0){throw '管理员操作未完成。'}
}
function New-KitAccount {
    if(Get-LocalUser -Name $account -ErrorAction SilentlyContinue){throw '账户已存在，未重置密码。'}
    $pass=Read-Host '为新标准账户 GeminiUser 设置独立密码，不能留空' -AsSecureString
    if(!$pass.Length){throw '密码为空。'}
    try {$u=New-LocalUser -Name $account -Password $pass -PasswordNeverExpires -Description 'Gemini desktop'}
    finally {$pass.Dispose()}
    if(!(Get-LocalGroupMember -SID 'S-1-5-32-545' | Where-Object {$_.SID.Value -eq $u.SID.Value})){
        Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $u
    }
}
function Get-KitRule([string]$sid) {
    # 不匹配 127.0.0.0/8 和 ::1，保留代理及浏览器登录回调。
    if($sid -notmatch '^S-1-5-21-\d+-\d+-\d+-\d+$'){throw '需要本机标准用户 SID。'}
    return @{
        Name="GeminiSetupKit-Out-$sid"
        DisplayName="GeminiSetupKit - GeminiUser - Block non-loopback"
        LocalUser="D:(A;;CC;;;$sid)"
        RemoteAddress=@('0.0.0.0-126.255.255.255','128.0.0.0-255.255.255.255','::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff')
        Action='Block'
        Direction='Outbound'
        Profile='Any'
        Enabled='True'
        Protocol='Any'
    }
}
function Set-KitFirewall {
    $u=Get-KitAccount
    $spec=Get-KitRule $u.SID.Value
    $existing=Get-NetFirewallRule -Name $spec.Name -PolicyStore PersistentStore -ErrorAction SilentlyContinue
    if($existing -and $existing.DisplayName -ne $spec.DisplayName){throw '检测到同名其他规则，已停止。'}
    if($Mode -eq 'Unblock'){
        if($existing){Remove-NetFirewallRule -Name $spec.Name -PolicyStore PersistentStore}
        if(Get-NetFirewallRule -Name $spec.Name -PolicyStore ActiveStore -ErrorAction SilentlyContinue){throw '规则仍然存在。'}
        return
    }
    if(Get-NetFirewallProfile -PolicyStore ActiveStore | Where-Object {$_.Enabled -ne 'True'}){
        throw '有防火墙配置文件未启用。没有修改系统防火墙开关。'
    }
    try {
        if(!$existing){New-NetFirewallRule @spec -PolicyStore PersistentStore | Out-Null}
        $active=Get-NetFirewallRule -Name $spec.Name -PolicyStore ActiveStore
        $security=$active | Get-NetFirewallSecurityFilter
        $addresses=@(($active | Get-NetFirewallAddressFilter).RemoteAddress)
        if($security.LocalUser -ne $spec.LocalUser -or $active.Enabled -ne 'True' -or $active.Direction -ne 'Outbound' -or $active.Action -ne 'Block' -or $active.Profile -ne 'Any' -or (Compare-Object $spec.RemoteAddress $addresses)){
            throw '规则读回不一致，未确认有效。'
        }
    } catch {
        if(!$existing){Remove-NetFirewallRule -Name $spec.Name -PolicyStore PersistentStore -ErrorAction SilentlyContinue}
        throw
    }
}
function Get-KitApp([string]$folder) {
    Get-ChildItem -Path "$folder\app-*\Gemini.exe" -File -ErrorAction SilentlyContinue |
        Where-Object {$_.Directory.Name -match '^app-\d+(\.\d+){1,3}$'} |
        Sort-Object {[version]$_.Directory.Name.Substring(4)} -Descending | Select-Object -First 1
}
function Test-KitPort([int]$number) {
    $client=New-Object Net.Sockets.TcpClient
    try {$client.Connect('127.0.0.1',$number)} catch {throw "无法连接 127.0.0.1:$number，请检查 Clash 的 Gemini 监听端口。"} finally {$client.Dispose()}
}
function Get-KitPreferences([string]$file) {
    if(!(Test-Path -LiteralPath $file)){return [pscustomobject]@{}}
    $raw=[IO.File]::ReadAllText($file)
    if(!$raw.TrimStart().StartsWith('{')){throw '原配置不是 JSON 对象，未覆盖。'}
    $data=ConvertFrom-Json -InputObject $raw
    if($data -isnot [pscustomobject]){throw '无法识别现有配置。'}
    return $data
}
function Set-KitPreferences([string]$file) {
    $data=Get-KitPreferences $file
    if($data.EnableProxyResolver -is [bool] -and $data.EnableProxyResolver){return}
    $data | Add-Member -NotePropertyName EnableProxyResolver -NotePropertyValue $true -Force
    $json=ConvertTo-Json -InputObject $data -Depth 100
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $file))
    $tmp=$file+'.'+[guid]::NewGuid()+'.tmp'
    [IO.File]::WriteAllText($tmp,$json,[Text.UTF8Encoding]::new($false))
    if([IO.File]::Exists($file)){[IO.File]::Replace($tmp,$file,$tmp+'.bak');Remove-Item -LiteralPath ($tmp+'.bak')}
    else{[IO.File]::Move($tmp,$file)}
    if((Get-KitPreferences $file).EnableProxyResolver -ne $true){throw '配置校验失败。'}
}
function Save-KitSettings {
    $stateFile=Join-Path $backup 'state.xml'
    if(Test-Path -LiteralPath $stateFile){return}
    $reg=Get-ItemProperty -LiteralPath $inet
    $state=@{ProxyEnable=$reg.ProxyEnable;ProxyServer=$reg.ProxyServer;FileExists=[IO.File]::Exists($pref)}
    foreach($key in $variables){$state[$key]=[Environment]::GetEnvironmentVariable($key,'User')}
    [void][IO.Directory]::CreateDirectory($backup)
    if($state.FileExists){[IO.File]::Copy($pref,(Join-Path $backup 'sys_preferences.json'),$true)}
    Export-Clixml -InputObject $state -LiteralPath $stateFile
}
function Restore-KitSettings {
    $state=Import-Clixml -LiteralPath (Join-Path $backup 'state.xml')
    foreach($k in @('ProxyEnable','ProxyServer')){
        if($null -eq $state[$k]){
            if((Get-Item -LiteralPath $inet).GetValueNames() -contains $k){Remove-ItemProperty -LiteralPath $inet -Name $k}
        }else{Set-ItemProperty -LiteralPath $inet -Name $k -Value $state[$k]}
    }
    foreach($key in $variables){[Environment]::SetEnvironmentVariable($key,$state[$key],'User')}
    $data=Get-KitPreferences $pref
    $original=Get-KitPreferences (Join-Path $backup 'sys_preferences.json')
    $data.PSObject.Properties.Remove('EnableProxyResolver')
    if($original.PSObject.Properties['EnableProxyResolver']){
        $data|Add-Member -NotePropertyName EnableProxyResolver -NotePropertyValue $original.EnableProxyResolver
    }
    if([IO.File]::Exists($pref)){
        if(!$state.FileExists -and !@($data.PSObject.Properties).Count){Remove-Item -LiteralPath $pref}
        else{[IO.File]::WriteAllText($pref,(ConvertTo-Json -InputObject $data -Depth 100),[Text.UTF8Encoding]::new($false))}
    }
}
function Test-KitInstaller([string]$file) {
    $signature=Get-AuthenticodeSignature -LiteralPath $file
    if($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(^|,\s*)CN=Google LLC(,|$)'){
        throw '安装包未通过 Google LLC 数字签名验证。'
    }
}
function Invoke-KitWorker {
    $who=[Security.Principal.WindowsIdentity]::GetCurrent()
    if($who.User.Value -ne $ExpectedSid -or $env:USERNAME -ne $account){throw '运行身份有误，已停止。'}
    $app=Get-KitApp $root
    if($Mode -eq 'Check'){
        $reg=Get-ItemProperty -LiteralPath $inet
        "当前身份 $($who.Name)"
        "已安装版本 $($app.Directory.Name)"
        "用户代理符合 $addr 预期 " + ($reg.ProxyEnable -eq 1 -and $reg.ProxyServer -eq $addr)
        foreach($key in $variables[0..2]){
            "$key 符合预期 " + ([Environment]::GetEnvironmentVariable($key,'User') -eq "http://$addr")
        }
        'EnableProxyResolver ' + ((Get-KitPreferences $pref).EnableProxyResolver -eq $true)
        '能看到 C:\Projects ' + (Test-Path -LiteralPath 'C:\Projects' -ErrorAction SilentlyContinue)
        Test-KitPort $Port
        '本机监听端口可连接。此项不代表外网请求一定成功。'
        return
    }
    if(Get-Process -Name Gemini -ErrorAction SilentlyContinue){throw '请先从系统托盘完全退出 Gemini，再重试。'}
    if($Mode -eq 'Restore'){Restore-KitSettings;return}
    Test-KitPort $Port
    $setup=Join-Path $PSScriptRoot 'GeminiSetup.exe'
    if(!$app){
        if(!(Test-Path -LiteralPath $setup)){throw '未找到已安装版本。请把官方 GeminiSetup.exe 放到工具文件夹中。'}
        Test-KitInstaller $setup
    }
    $null=Get-KitPreferences $pref
    Save-KitSettings
    Set-ItemProperty -LiteralPath $inet -Name ProxyServer -Type String -Value $addr
    Set-ItemProperty -LiteralPath $inet -Name ProxyEnable -Type DWord -Value 1
    foreach($key in $variables){
        $value=if($key -eq 'NO_PROXY'){'localhost,127.0.0.1,::1'}else{"http://$addr"}
        [Environment]::SetEnvironmentVariable($key,$value,'User')
        [Environment]::SetEnvironmentVariable($key,$value,'Process')
        if([Environment]::GetEnvironmentVariable($key,'User') -ne $value){throw "环境变量写入失败 $key"}
    }
    $reg=Get-ItemProperty -LiteralPath $inet
    if($reg.ProxyServer -ne $addr -or $reg.ProxyEnable -ne 1){throw 'Windows 用户代理写入失败。'}
    if(!$app){
        Start-Process -FilePath $setup -WorkingDirectory $PSScriptRoot -PassThru | Out-Null
        Read-Host '请完成安装。若 Gemini 自动启动，请从托盘退出后在此按回车' | Out-Null
        $app=Get-KitApp $root
        if(!$app){throw '未检测到 GeminiUser 下的安装，请检查安装结果。'}
        if(Get-Process -Name Gemini -ErrorAction SilentlyContinue){throw '请退出 Gemini 后重新选择安装或修复。'}
    }
    Set-KitPreferences $pref
    Write-Host "已核验 $($app.Directory.Name)，代理端口 $Port，EnableProxyResolver 已开启。"
}
function New-KitLink {
    $ws=New-Object -ComObject WScript.Shell
    $link=$ws.CreateShortcut($desktopLink)
    if((Test-Path -LiteralPath $desktopLink) -and ($link.TargetPath -ne $runas -or $link.Arguments -notlike '*/user:GeminiUser *')){
        throw '发现同名其他快捷方式，未覆盖。'
    }
    # 快捷方式只引用用户本机的已安装版本，不依赖工具所在目录。
    $launch='$app=Get-ChildItem -Path ($env:LOCALAPPDATA+''\Google\Gemini\app-*\Gemini.exe'') -File | Where-Object {$_.Directory.Name -match ''^app-\d+(\.\d+){1,3}$''} | Sort-Object {[version]$_.Directory.Name.Substring(4)} -Descending | Select-Object -First 1; if($app){Start-Process -FilePath $app.FullName -WorkingDirectory $app.DirectoryName -WindowStyle Normal}'
    $arguments='/profile /savecred /user:GeminiUser "'+$engine+' -NoProfile -NonInteractive -WindowStyle Hidden -Command '+$launch+'"'
    $link.TargetPath=$runas
    $link.Arguments=$arguments
    $link.WorkingDirectory="$env:SystemRoot\System32"
    $link.IconLocation="$env:SystemRoot\System32\shell32.dll,13"
    $link.Description='GeminiUser - Gemini'
    $link.Save()
    if($ws.CreateShortcut($desktopLink).Arguments -cne $arguments){throw '快捷方式校验失败。'}
    Write-Host "桌面快捷方式已就绪 $desktopLink"
}
function Invoke-KitProfile([string]$action) {
    $u=Get-KitAccount
    $me=[Security.Principal.WindowsIdentity]::GetCurrent().User
    if($me.Value -eq $u.SID.Value){throw '请在日常账户中运行工具。'}
    $setup=Join-Path $PSScriptRoot 'GeminiSetup.exe'
    if($action -eq 'Configure'){
        Test-KitPort $Port
        if(Test-Path -LiteralPath $setup){Test-KitInstaller $setup}
    }
    # 临时目录只允许当前用户写、GeminiUser 读。状态文件只传回检查摘要和操作结果。
    $base=[Environment]::GetFolderPath('CommonDocuments')
    $stage=Join-Path $base ('GeminiKit-'+[guid]::NewGuid().ToString('N'))
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($me,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($u.SID,'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow'))
    [void][IO.Directory]::CreateDirectory($stage,$acl)
    $worker=Join-Path $stage 'Setup.ps1'
    $result=Join-Path $stage 'result.txt'
    $installer=Join-Path $stage 'GeminiSetup.exe'
    try {
        [IO.File]::Copy($scriptFile,$worker)
        if($action -eq 'Configure' -and (Test-Path -LiteralPath $setup)){[IO.File]::Copy($setup,$installer)}
        [IO.File]::WriteAllText($result,'')
        $perm=Get-Acl -LiteralPath $result
        $perm.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($u.SID,'Write','Allow'))
        Set-Acl -LiteralPath $result -AclObject $perm
        Write-Host '如提示输入 GeminiUser 密码，请在此输入，密码不回显。'
        $options=if($action -eq 'Check'){' -NonInteractive -WindowStyle Hidden'}else{''}
        # 让子进程将脚本加载失败的原因也写回主窗口。
        $quotedWorker=$worker.Replace("'","''")
        $quotedResult=$result.Replace("'","''")
        $command="try { & '$quotedWorker' -Mode $action -Port $Port -ExpectedSid '$($u.SID.Value)' } catch { [IO.File]::WriteAllLines('$quotedResult',[string[]]@(`$_.Exception.Message,'FAIL')) }"
        $line=$engine+' -NoProfile'+$options+' -ExecutionPolicy RemoteSigned -Command '+$command
        $argsLine='/profile /savecred /user:GeminiUser "'+$line.Replace('"','\"')+'"'
        # 在 Windows PowerShell 5.1 下直接持有进程句柄，避免读到空退出码。
        $info=[Diagnostics.ProcessStartInfo]::new($runas,$argsLine)
        $info.UseShellExecute=$false
        $info.WorkingDirectory="$env:SystemRoot\System32"
        $proc=[Diagnostics.Process]::Start($info)
        try {
            $proc.WaitForExit()
            $code=$proc.ExitCode
        } finally {$proc.Dispose()}
        if($code -ne 0){throw "runas 退出码 $code，请查看上方的 Windows 错误信息。"}
        # runas 先于工作进程结束，等工作进程写完最后一行再清理。
        $end=if($action -eq 'Check'){(Get-Date).AddSeconds(45)}else{(Get-Date).AddMinutes(30)}
        do {
            Start-Sleep -Milliseconds 300
            try {$lines=[IO.File]::ReadAllLines($result)} catch [IO.IOException] { $lines=@() }
            if((Get-Date) -gt $end){throw '工作进程未及时返回结果。请检查 PowerShell 执行策略及临时目录权限。'}
        } until ($lines.Length -gt 0 -and $lines[-1] -in 'OK','FAIL')
        for($i=0;$i -lt $lines.Length-1;$i++){Write-Host $lines[$i]}
        if($lines[-1] -ne 'OK'){throw '本次操作未完成，请查看上方提示。'}
        if($action -eq 'Configure'){New-KitLink}
    } finally {
        foreach($f in @($worker,$result,$installer)){
            if([IO.File]::Exists($f)){Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue}
        }
        if([IO.Directory]::Exists($stage)){try{[IO.Directory]::Delete($stage,$false)}catch{Write-Warning "临时目录仍在使用 $stage"}}
    }
}
function Show-KitMenu {
    Write-Host 'Gemini 桌面版  |  独立账户 GeminiUser  |  请用日常账户启动'
    Write-Host '1  安装或修复（设置用户代理、启用代理解析、创建桌面快捷方式）'
    Write-Host '2  检查当前设置（不改代理或 Gemini 配置）'
    Write-Host '3  启用防火墙限制，阻止 GeminiUser 的非回环出站，含局域网'
    Write-Host '4  移除本工具的防火墙限制'
    Write-Host '5  恢复首次运行前的代理设置和 Gemini 代理开关'
    $choice=Read-Host '请选择 1 至 5，直接回车退出'
    if($choice -notin '1','2','3','4','5'){return}
    if($choice -in '1','2'){
        $rawPort=Read-Host 'Gemini 本地代理端口，回车使用 18081'
        if($rawPort){$script:Port=[int]$rawPort}
        if($script:Port -lt 1 -or $script:Port -gt 65535){throw '端口范围有误。'}
    }
    if($choice -eq '1' -and !(Get-LocalUser -Name $account -ErrorAction SilentlyContinue)){
        Test-KitPort $script:Port
        if(!(Test-Path -LiteralPath (Join-Path $PSScriptRoot 'GeminiSetup.exe'))){throw '首次安装请将官方 GeminiSetup.exe 放在工具旁。'}
        Test-KitInstaller (Join-Path $PSScriptRoot 'GeminiSetup.exe')
        Write-Host '将新建 GeminiUser 标准账户，密码不过期。'
        Invoke-KitAdmin 'Create'
    }
    $u=Get-KitAccount
    $spec=Get-KitRule $u.SID.Value
    switch($choice){
        '1' {Invoke-KitProfile 'Configure'}
        '2' {
            $rule=Get-NetFirewallRule -Name $spec.Name -PolicyStore ActiveStore -ErrorAction SilentlyContinue
            if($rule){Write-Host '本工具防火墙规则 Enabled' $rule.Enabled}else{Write-Host '未检测到本工具的活动防火墙规则或无权读取。'}
            Invoke-KitProfile 'Check'
        }
        '3' {
            Write-Host '此限制也可能阻断更新和子进程。请先确认本地代理正常，关闭 Gemini 后操作。'
            if((Read-Host '确认只限制 GeminiUser，请输入 YES') -cne 'YES'){return}
            Invoke-KitAdmin 'Block' $u.SID.Value
            Write-Host '规则已读回，仍需实际验证网络行为。'
        }
        '4' {Invoke-KitAdmin 'Unblock' $u.SID.Value}
        '5' {Invoke-KitProfile 'Restore'}
    }
    Write-Host '操作完成。'
}
if($Mode -eq 'Library'){return}
if($Mode -in 'Configure','Check','Restore'){
    $report=@()
    $status='FAIL'
    try {
        if($Mode -eq 'Check'){$report=@(Invoke-KitWorker)}else{Invoke-KitWorker}
        $status='OK'
    } catch {
        $report=@($_.Exception.Message)
    }
    [IO.File]::WriteAllLines((Join-Path $PSScriptRoot 'result.txt'),[string[]]($report+@($status)))
    exit
}
try {
    if($Mode -eq 'Menu'){Show-KitMenu}
    elseif($Mode -eq 'Create'){New-KitAccount}
    else{Set-KitFirewall}
} catch {
    Write-Warning $_.Exception.Message
    if($Mode -ne 'Menu'){Read-Host '按回车关闭' | Out-Null}
    exit 1
}
