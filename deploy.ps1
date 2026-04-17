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

# ============ 工具路径配置 ============
# WinSCP pscp 路径（用于密码认证的 SCP 传输）
$Script:PscpPath = "pscp"
# PuTTY plink 路径（用于 SSH 远程执行）
$Script:PlinkPath = "plink"

# ============ 运行时变量 ============
$Script:ProjectType = $null
$Script:RemoteDir = $null
$Script:DockerScript = $null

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

# ============ SCP 传输 ============
function Invoke-ScpTransfer {
    param(
        [string]$LocalPath,
        [string]$RemoteDir,
        [string]$ProjectType
    )

    Write-Log "开始传输..."

    # 检查 pscp 是否可用
    $PscpCommand = Get-Command $Script:PscpPath -ErrorAction SilentlyContinue
    if (-not $PscpCommand) {
        Write-ErrorLog "未找到 pscp 命令，请安装 WinSCP 或将 pscp 添加到 PATH"
        Write-Log "下载地址: https://winscp.net/eng/docs/command_line"
        exit 1
    }

    # 检查 plink 是否可用（用于创建远程目录）
    $PlinkCommand = Get-Command $Script:PlinkPath -ErrorAction SilentlyContinue
    if (-not $PlinkCommand) {
        Write-ErrorLog "未找到 plink 命令，请安装 PuTTY 或将 plink 添加到 PATH"
        Write-Log "下载地址: https://www.putty.org/"
        exit 1
    }

    # 先通过 SSH 创建远程目录
    Write-Log "创建远程目录: $RemoteDir"
    $MkdirResult = & $Script:PlinkPath -ssh -batch -pw $Script:ServerPassword "$Script:ServerUser@$Script:ServerHost" "mkdir -p $RemoteDir" 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-WarningLog "创建远程目录可能失败，继续尝试传输..."
    }

    # 构建远程路径
    $RemotePath = "$Script:ServerUser@$Script:ServerHost`:$RemoteDir"

    # pscp 参数：-pw 密码认证，-r 递归传输目录
    if ($ProjectType -eq "vue") {
        # Vue 项目传输整个 dist 目录
        $ScpArgs = @(
            "-pw", $Script:ServerPassword,
            "-r",
            "-batch",
            $LocalPath,
            $RemotePath
        )
    }
    else {
        # Spring Boot 传输 jar 文件
        $ScpArgs = @(
            "-pw", $Script:ServerPassword,
            "-batch",
            $LocalPath,
            $RemotePath
        )
    }

    try {
        # 重置 LASTEXITCODE
        $global:LASTEXITCODE = 0

        $TransferResult = & $Script:PscpPath @ScpArgs 2>&1
        Write-Host $TransferResult

        if ($LASTEXITCODE -ne 0) {
            Write-ErrorLog "SCP 传输失败 (退出码: $LASTEXITCODE)"
            exit 1
        }

        Write-Success "传输完成"
    }
    catch {
        Write-ErrorLog "SCP 传输异常: $_"
        exit 1
    }
}

# ============ SSH 远程执行 ============
function Invoke-RemoteScript {
    param(
        [string]$DockerScript,
        [string]$RemoteDir,
        [string]$ArtifactName,
        [string]$ProjectType
    )

    Write-Log "执行远程脚本..."

    # 检查 plink 是否可用
    $PlinkCommand = Get-Command $Script:PlinkPath -ErrorAction SilentlyContinue
    if (-not $PlinkCommand) {
        Write-ErrorLog "未找到 plink 命令，请安装 PuTTY 或将 plink 添加到 PATH"
        Write-Log "下载地址: https://www.putty.org/"
        exit 1
    }

    # 构建远程命令
    if ($ProjectType -eq "vue") {
        # Vue 项目：RemoteDir 已经是 dist 目录的父目录，传输后目录名为 dist
        $RemoteCommand = "$DockerScript $RemoteDir/dist $ProjectType"
    }
    else {
        # Spring Boot：传递 jar 文件路径
        $RemoteCommand = "$DockerScript $RemoteDir/$ArtifactName $ProjectType"
    }

    Write-Log "远程命令: $RemoteCommand"

    # plink 参数
    $PlinkArgs = @(
        "-ssh",
        "-batch",
        "-pw", $Script:ServerPassword,
        "$Script:ServerUser@$Script:ServerHost",
        $RemoteCommand
    )

    try {
        # 重置 LASTEXITCODE
        $global:LASTEXITCODE = 0

        $Result = & $Script:PlinkPath @PlinkArgs 2>&1
        Write-Host $Result

        if ($LASTEXITCODE -ne 0) {
            Write-ErrorLog "远程脚本执行失败 (退出码: $LASTEXITCODE)"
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

    # 1. 检测项目类型
    $Script:ProjectType = Get-ProjectType -ProjectPath $ProjectPath

    # 2. 加载配置
    $Config = Get-DeployConfig -ProjectPath $ProjectPath
    Set-DeployConfig -Config $Config -ProjectType $Script:ProjectType

    # 3. 本地打包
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

    # 4. SCP 传输
    Invoke-ScpTransfer -LocalPath $ArtifactPath -RemoteDir $Script:RemoteDir -ProjectType $Script:ProjectType

    # 5. SSH 远程执行
    Invoke-RemoteScript -DockerScript $Script:DockerScript -RemoteDir $Script:RemoteDir -ArtifactName $ArtifactName -ProjectType $Script:ProjectType

    # 6. 完成
    Write-Success "部署成功!"
}

# 执行部署
Invoke-Deploy -ProjectPath $ProjectPath
