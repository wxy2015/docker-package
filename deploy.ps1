#Requires -Version 5.1

<#
.SYNOPSIS
    自动化部署工具 - 支持 Spring Boot 和 Vue 项目

.DESCRIPTION
    自动检测项目类型，执行打包，传输到远程服务器，并触发 Docker 镜像构建

.PARAMETER ProjectPath
    项目目录路径（必须包含 pom.xml 或 package.json）

.EXAMPLE
    .\deploy.ps1 D:\workspace\my-backend
    .\deploy.ps1 D:\workspace\my-frontend
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true, Position=0)]
    [ValidateScript({
        if (-not (Test-Path $_)) {
            throw "项目目录不存在: $_"
        }
        if (-not (Test-Path $_ -PathType Container)) {
            throw "指定的路径不是目录: $_"
        }
        return $true
    })]
    [string]$ProjectPath
)

# ============ 服务器配置 ============
$Script:ServerHost = "192.168.1.100"
$Script:ServerUser = "root"
$Script:ServerPassword = "your-password"

# ============ 默认配置（交互式输入的默认值）============
$Script:DefaultRemoteDir = "/opt/deploy/jars"
$Script:DefaultDockerScript = "/opt/scripts/build-docker.sh"

# ============ 运行时变量 ============
$Script:ProjectType = $null
$Script:RemoteDir = $null
$Script:DockerScript = $null
$Script:SSHCredential = $null
$Script:SSHSession = $null

# ============ 日志函数 ============
function Write-Log {
    param([string]$Message)
    Write-Host "[部署工具] $Message" -ForegroundColor Cyan
}

function Write-Success {
    param([string]$Message)
    Write-Host "[部署工具] $Message" -ForegroundColor Green
}

function Write-ErrorLog {
    param([string]$Message)
    Write-Host "[部署工具] 错误: $Message" -ForegroundColor Red
}

function Write-WarningLog {
    param([string]$Message)
    Write-Host "[部署工具] 警告: $Message" -ForegroundColor Yellow
}

# ============ 依赖检查 ============
function Test-Dependencies {
    Write-Log "检查依赖..."

    # 检查 Posh-SSH 模块
    $PoshSSH = Get-Module -ListAvailable -Name Posh-SSH | Select-Object -First 1

    if (-not $PoshSSH) {
        Write-WarningLog "未安装 Posh-SSH 模块"
        Write-Log "正在自动安装 Posh-SSH..."

        try {
            # 检查是否有 NuGet 提供程序
            $NuGet = Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue
            if (-not $NuGet) {
                Write-Log "安装 NuGet 提供程序..."
                Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope CurrentUser
            }

            # 设置 PSGallery 为受信任（可选，避免提示）
            Set-PSRepository -Name PSGallery -InstallationPolicy Trusted

            # 安装 Posh-SSH
            Install-Module -Name Posh-SSH -Repository PSGallery -Force -Scope CurrentUser

            Write-Success "Posh-SSH 安装完成"
        }
        catch {
            Write-ErrorLog "自动安装 Posh-SSH 失败: $_"
            Write-Log "请手动执行: Install-Module -Name Posh-SSH -Repository PSGallery -Force"
            exit 1
        }
    }
    else {
        Write-Log "Posh-SSH 已安装 (版本: $($PoshSSH.Version))"
    }

    # 导入模块
    try {
        Import-Module Posh-SSH -ErrorAction Stop
        Write-Success "依赖检查通过"
    }
    catch {
        Write-ErrorLog "加载 Posh-SSH 模块失败: $_"
        exit 1
    }
}

# ============ SSH 连接管理 ============
function New-SSHCredential {
    $SecurePassword = ConvertTo-SecureString $Script:ServerPassword -AsPlainText -Force
    $Script:SSHCredential = New-Object System.Management.Automation.PSCredential($Script:ServerUser, $SecurePassword)
}

function New-SSHConnection {
    param(
        [string]$ComputerName,
        [System.Management.Automation.PSCredential]$Credential
    )

    Write-Log "建立 SSH 连接: $ComputerName"

    # 移除现有会话（如果有）
    Get-SSHSession | Where-Object { $_.Host -eq $ComputerName } | Remove-SSHSession | Out-Null

    try {
        $Session = New-SSHSession -ComputerName $ComputerName -Credential $Credential -AcceptKey -ErrorAction Stop
        $Script:SSHSession = $Session
        Write-Success "SSH 连接成功"
        return $Session
    }
    catch {
        Write-ErrorLog "SSH 连接失败: $_"
        Write-Log "请检查服务器地址、用户名、密码是否正确"
        exit 1
    }
}

function Remove-SSHConnection {
    if ($Script:SSHSession) {
        Remove-SSHSession -SessionId $Script:SSHSession.SessionId | Out-Null
        $Script:SSHSession = $null
    }
}

# ============ 项目类型检测 ============
function Get-ProjectType {
    param([string]$ProjectPath)

    $PomXmlPath = Join-Path $ProjectPath "pom.xml"
    $PackageJsonPath = Join-Path $ProjectPath "package.json"

    if (Test-Path $PomXmlPath) {
        Write-Log "检测到 Spring Boot 项目"
        return "springboot"
    }
    elseif (Test-Path $PackageJsonPath) {
        Write-Log "检测到 Vue 项目"
        return "vue"
    }
    else {
        Write-ErrorLog "无法识别项目类型，未找到 pom.xml 或 package.json"
        Write-ErrorLog "项目目录: $ProjectPath"
        exit 1
    }
}

# ============ 配置加载 ============
function Get-DeployConfig {
    param([string]$ProjectPath)

    $ConfigFile = Join-Path $ProjectPath "deploy-remote.conf"
    $Config = @{
        RemoteDir = $null
        DockerScript = $null
    }

    if (Test-Path $ConfigFile) {
        Write-Log "加载配置: deploy-remote.conf"

        Get-Content $ConfigFile | ForEach-Object {
            $Line = $_.Trim()

            # 跳过注释和空行
            if ($Line -match '^#' -or $Line -eq '') {
                return
            }

            # 解析 key=value
            if ($Line -match '^([^=]+)=(.*)$') {
                $Key = $Matches[1].Trim()
                $Value = $Matches[2].Trim()

                switch ($Key) {
                    "remote_dir" { $Config.RemoteDir = $Value }
                    "docker_script" { $Config.DockerScript = $Value }
                }
            }
        }
    }

    return $Config
}

function Read-InteractiveConfig {
    param(
        [string]$ProjectType
    )

    Write-Log "未找到 deploy-remote.conf，请输入配置："

    # 根据项目类型设置默认远程目录
    if ($ProjectType -eq "vue") {
        $DefaultRemoteDir = "/opt/deploy/dist"
    } else {
        $DefaultRemoteDir = $Script:DefaultRemoteDir
    }

    # 只在 RemoteDir 缺失时读取
    if (-not $Script:RemoteDir) {
        $RemoteDirInput = Read-Host "远程目录 [$DefaultRemoteDir]"
        if ([string]::IsNullOrWhiteSpace($RemoteDirInput)) {
            $Script:RemoteDir = $DefaultRemoteDir
        } else {
            $Script:RemoteDir = $RemoteDirInput
        }
    }

    # 只在 DockerScript 缺失时读取
    if (-not $Script:DockerScript) {
        $DockerScriptInput = Read-Host "Docker脚本路径 [$Script:DefaultDockerScript]"
        if ([string]::IsNullOrWhiteSpace($DockerScriptInput)) {
            $Script:DockerScript = $Script:DefaultDockerScript
        } else {
            $Script:DockerScript = $DockerScriptInput
        }
    }
}

function Set-DeployConfig {
    param(
        [hashtable]$Config,
        [string]$ProjectType
    )

    $ConfigSource = @{}

    if ($Config.RemoteDir) {
        $Script:RemoteDir = $Config.RemoteDir
        $ConfigSource['RemoteDir'] = '配置文件'
    }

    if ($Config.DockerScript) {
        $Script:DockerScript = $Config.DockerScript
        $ConfigSource['DockerScript'] = '配置文件'
    }

    # 如果有任何配置缺失，使用交互式输入补充
    if (-not $Script:RemoteDir -or -not $Script:DockerScript) {
        Read-InteractiveConfig -ProjectType $ProjectType
    }

    # 输出配置信息（包含来源）
    $RemoteDirSource = if ($ConfigSource['RemoteDir']) { '配置文件' } else { '交互输入' }
    $DockerScriptSource = if ($ConfigSource['DockerScript']) { '配置文件' } else { '交互输入' }

    Write-Log "远程目录: $Script:RemoteDir ($RemoteDirSource)"
    Write-Log "Docker脚本: $Script:DockerScript ($DockerScriptSource)"
}

# ============ 本地打包 ============
function Invoke-SpringBootBuild {
    param([string]$ProjectPath)

    Write-Log "开始打包 Spring Boot 项目..."

    # 检查 mvn 是否可用
    $MvnCommand = Get-Command "mvn" -ErrorAction SilentlyContinue
    if (-not $MvnCommand) {
        Write-ErrorLog "未找到 mvn 命令，请安装 Maven 并添加到 PATH"
        Write-Log "下载地址: https://maven.apache.org/download.cgi"
        exit 1
    }

    Push-Location $ProjectPath

    try {
        # 重置 LASTEXITCODE
        $global:LASTEXITCODE = 0

        $BuildResult = & mvn clean package -DskipTests 2>&1
        $BuildOutput = $BuildResult | Out-String

        if ($LASTEXITCODE -ne 0) {
            Write-ErrorLog "Maven 打包失败 (退出码: $LASTEXITCODE)"
            Write-Host $BuildOutput
            exit 1
        }

        # 查找生成的 jar 文件
        $TargetDir = Join-Path $ProjectPath "target"
        $JarFile = Get-ChildItem -Path $TargetDir -Filter "*.jar" |
                   Where-Object { $_.Name -notmatch "original" } |
                   Select-Object -First 1

        if (-not $JarFile) {
            Write-ErrorLog "未找到打包后的 jar 文件"
            exit 1
        }

        Write-Success "打包完成: $($JarFile.FullName)"
        return $JarFile.FullName
    }
    finally {
        Pop-Location
    }
}

function Invoke-VueBuild {
    param([string]$ProjectPath)

    Write-Log "开始打包 Vue 项目..."

    # 检查 npm 是否可用
    $NpmCommand = Get-Command "npm" -ErrorAction SilentlyContinue
    if (-not $NpmCommand) {
        Write-ErrorLog "未找到 npm 命令，请安装 Node.js 并添加到 PATH"
        Write-Log "下载地址: https://nodejs.org/"
        exit 1
    }

    Push-Location $ProjectPath

    try {
        # 重置 LASTEXITCODE
        $global:LASTEXITCODE = 0

        $BuildResult = & npm run build 2>&1
        $BuildOutput = $BuildResult | Out-String

        if ($LASTEXITCODE -ne 0) {
            Write-ErrorLog "npm build 失败 (退出码: $LASTEXITCODE)"
            Write-Host $BuildOutput
            exit 1
        }

        $DistDir = Join-Path $ProjectPath "dist"

        if (-not (Test-Path $DistDir)) {
            Write-ErrorLog "未找到 dist 目录"
            exit 1
        }

        Write-Success "打包完成: $DistDir"
        return $DistDir
    }
    finally {
        Pop-Location
    }
}

# ============ SCP 传输 (Posh-SSH) ============
function Invoke-ScpTransfer {
    param(
        [string]$LocalPath,
        [string]$RemoteDir,
        [string]$ProjectType
    )

    Write-Log "开始传输..."

    # 确保远程目录存在
    Write-Log "创建远程目录: $RemoteDir"
    $MkdirResult = Invoke-SSHCommand -SessionId $Script:SSHSession.SessionId -Command "mkdir -p $RemoteDir"
    if ($MkdirResult.ExitStatus -ne 0) {
        Write-WarningLog "创建远程目录可能失败，继续尝试传输..."
    }

    if ($ProjectType -eq "vue") {
        # Vue 项目传输整个 dist 目录
        Write-Log "传输目录: $LocalPath -> $RemoteDir"

        try {
            Set-SCPFolder -ComputerName $Script:ServerHost -Credential $Script:SSHCredential -LocalFolder $LocalPath -RemoteFolder $RemoteDir -AcceptKey
            Write-Success "传输完成"
        }
        catch {
            Write-ErrorLog "SCP 传输失败: $_"
            exit 1
        }
    }
    else {
        # Spring Boot 传输 jar 文件
        Write-Log "传输文件: $LocalPath -> $RemoteDir"

        try {
            Set-SCPFile -ComputerName $Script:ServerHost -Credential $Script:SSHCredential -LocalFile $LocalPath -RemotePath $RemoteDir -AcceptKey
            Write-Success "传输完成"
        }
        catch {
            Write-ErrorLog "SCP 传输失败: $_"
            exit 1
        }
    }
}

# ============ SSH 远程执行 (Posh-SSH) ============
function Invoke-RemoteScript {
    param(
        [string]$DockerScript,
        [string]$RemoteDir,
        [string]$ArtifactName,
        [string]$ProjectType
    )

    Write-Log "执行远程脚本..."

    # 构建远程命令
    if ($ProjectType -eq "vue") {
        $RemoteCommand = "$DockerScript $RemoteDir/dist $ProjectType"
    }
    else {
        $RemoteCommand = "$DockerScript $RemoteDir/$ArtifactName $ProjectType"
    }

    Write-Log "远程命令: $RemoteCommand"

    try {
        $Result = Invoke-SSHCommand -SessionId $Script:SSHSession.SessionId -Command $RemoteCommand

        # 输出远程命令结果
        if ($Result.Output) {
            Write-Host $Result.Output
        }

        if ($Result.Error) {
            Write-Host $Result.Error -ForegroundColor Red
        }

        if ($Result.ExitStatus -ne 0) {
            Write-ErrorLog "远程脚本执行失败 (退出码: $($Result.ExitStatus))"
            exit 1
        }

        Write-Success "Docker 镜像构建完成"
    }
    catch {
        Write-ErrorLog "SSH 执行异常: $_"
        exit 1
    }
}

# ============ 主执行流程 ============
function Invoke-Deploy {
    param([string]$ProjectPath)

    Write-Log "项目目录: $ProjectPath"

    # 1. 检查依赖
    Test-Dependencies

    # 2. 创建 SSH 凭据
    New-SSHCredential

    # 3. 建立 SSH 连接
    New-SSHConnection -ComputerName $Script:ServerHost -Credential $Script:SSHCredential

    try {
        # 4. 检测项目类型
        $Script:ProjectType = Get-ProjectType -ProjectPath $ProjectPath

        # 5. 加载配置
        $Config = Get-DeployConfig -ProjectPath $ProjectPath
        Set-DeployConfig -Config $Config -ProjectType $Script:ProjectType

        # 6. 本地打包
        $ArtifactPath = $null
        $ArtifactName = $null

        if ($Script:ProjectType -eq "springboot") {
            $ArtifactPath = Invoke-SpringBootBuild -ProjectPath $ProjectPath
            $ArtifactName = Split-Path $ArtifactPath -Leaf
        }
        elseif ($Script:ProjectType -eq "vue") {
            $ArtifactPath = Invoke-VueBuild -ProjectPath $ProjectPath
            $ArtifactName = "dist"
        }

        # 7. SCP 传输
        Invoke-ScpTransfer -LocalPath $ArtifactPath -RemoteDir $Script:RemoteDir -ProjectType $Script:ProjectType

        # 8. SSH 远程执行
        Invoke-RemoteScript -DockerScript $Script:DockerScript -RemoteDir $Script:RemoteDir -ArtifactName $ArtifactName -ProjectType $Script:ProjectType

        # 9. 完成
        Write-Success "部署成功!"
    }
    finally {
        # 清理 SSH 连接
        Remove-SSHConnection
    }
}

# 执行部署
Invoke-Deploy -ProjectPath $ProjectPath
