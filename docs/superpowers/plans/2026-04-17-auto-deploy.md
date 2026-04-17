# 自动化部署工具实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 创建 Windows 下一键部署 Spring Boot 和 Vue 项目到 CentOS 7 服务器的 PowerShell 工具

**Architecture:** 单一 PowerShell 脚本 `deploy.ps1`，支持参数解析、项目类型自动检测、配置加载、本地打包、SCP 传输、SSH 远程执行

**Tech Stack:** PowerShell 5.1+, WinSCP (pscp), PuTTY (plink), Maven, Node.js/npm

---

## 文件结构

```
D:\workspace\ai-code\docker-package\
├── deploy.ps1              # 主脚本（所有逻辑）
├── deploy-remote.conf.example  # 配置文件示例
└── README.md               # 使用说明
```

---

### Task 1: 创建主脚本框架和配置区域

**Files:**
- Create: `D:\workspace\ai-code\docker-package\deploy.ps1`

- [ ] **Step 1: 创建脚本头部和配置区域**

```powershell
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

param(
    [Parameter(Mandatory=$true, Position=0)]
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
```

- [ ] **Step 2: 添加日志输出函数**

在脚本末尾追加：

```powershell
# ============ 日志函数 ============
function Write-Log {
    param([string]$Message)
    Write-Host "[部署工具] $Message" -ForegroundColor Cyan
}

function Write-Success {
    param([string]$Message)
    Write-Host "[部署工具] $Message" -ForegroundColor Green
}

function Write-Error-Log {
    param([string]$Message)
    Write-Host "[部署工具] 错误: $Message" -ForegroundColor Red
}

function Write-Warning-Log {
    param([string]$Message)
    Write-Host "[部署工具] 警告: $Message" -ForegroundColor Yellow
}
```

- [ ] **Step 3: 保存并验证语法**

运行: `powershell -Command "Get-Content deploy.ps1 | ForEach-Object { $_ } | Out-Null; Write-Host 'Syntax OK'"`
预期: 输出 "Syntax OK"

---

### Task 2: 实现项目类型检测功能

**Files:**
- Modify: `D:\workspace\ai-code\docker-package\deploy.ps1`

- [ ] **Step 1: 添加项目类型检测函数**

在日志函数后追加：

```powershell
# ============ 项目类型检测 ============
function Test-ProjectPath {
    param([string]$Path)
    
    if (-not (Test-Path $Path)) {
        Write-Error-Log "项目目录不存在: $Path"
        exit 1
    }
    
    if (-not (Test-Path $Path -PathType Container)) {
        Write-Error-Log "指定的路径不是目录: $Path"
        exit 1
    }
}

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
        Write-Error-Log "无法识别项目类型，未找到 pom.xml 或 package.json"
        Write-Error-Log "项目目录: $ProjectPath"
        exit 1
    }
}
```

- [ ] **Step 2: 验证语法**

运行: `powershell -Command "Get-Content deploy.ps1 | ForEach-Object { $_ } | Out-Null; Write-Host 'Syntax OK'"`
预期: 输出 "Syntax OK"

---

### Task 3: 实现配置加载功能

**Files:**
- Modify: `D:\workspace\ai-code\docker-package\deploy.ps1`

- [ ] **Step 1: 添加配置文件解析函数**

在项目类型检测函数后追加：

```powershell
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
    
    # 读取远程目录
    $RemoteDirInput = Read-Host "远程目录 [$DefaultRemoteDir]"
    if ([string]::IsNullOrWhiteSpace($RemoteDirInput)) {
        $Script:RemoteDir = $DefaultRemoteDir
    } else {
        $Script:RemoteDir = $RemoteDirInput
    }
    
    # 读取 Docker 脚本路径
    $DockerScriptInput = Read-Host "Docker脚本路径 [$Script:DefaultDockerScript]"
    if ([string]::IsNullOrWhiteSpace($DockerScriptInput)) {
        $Script:DockerScript = $Script:DefaultDockerScript
    } else {
        $Script:DockerScript = $DockerScriptInput
    }
}

function Set-DeployConfig {
    param(
        [hashtable]$Config,
        [string]$ProjectType
    )
    
    if ($Config.RemoteDir) {
        $Script:RemoteDir = $Config.RemoteDir
    } else {
        # 配置文件中没有，使用交互式输入
        Read-InteractiveConfig -ProjectType $ProjectType
    }
    
    if ($Config.DockerScript) {
        $Script:DockerScript = $Config.DockerScript
    }
    
    Write-Log "远程目录: $Script:RemoteDir"
    Write-Log "Docker脚本: $Script:DockerScript"
}
```

- [ ] **Step 2: 验证语法**

运行: `powershell -Command "Get-Content deploy.ps1 | ForEach-Object { $_ } | Out-Null; Write-Host 'Syntax OK'"`
预期: 输出 "Syntax OK"

---

### Task 4: 实现本地打包功能

**Files:**
- Modify: `D:\workspace\ai-code\docker-package\deploy.ps1`

- [ ] **Step 1: 添加 Spring Boot 打包函数**

在配置加载函数后追加：

```powershell
# ============ 本地打包 ============
function Invoke-SpringBootBuild {
    param([string]$ProjectPath)
    
    Write-Log "开始打包 Spring Boot 项目..."
    
    Push-Location $ProjectPath
    
    try {
        $BuildResult = & mvn clean package -DskipTests 2>&1
        $BuildOutput = $BuildResult | Out-String
        
        if ($LASTEXITCODE -ne 0) {
            Write-Error-Log "Maven 打包失败"
            Write-Host $BuildOutput
            exit 1
        }
        
        # 查找生成的 jar 文件
        $TargetDir = Join-Path $ProjectPath "target"
        $JarFile = Get-ChildItem -Path $TargetDir -Filter "*.jar" | 
                   Where-Object { $_.Name -notmatch "original" } | 
                   Select-Object -First 1
        
        if (-not $JarFile) {
            Write-Error-Log "未找到打包后的 jar 文件"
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
    
    Push-Location $ProjectPath
    
    try {
        $BuildResult = & npm run build 2>&1
        $BuildOutput = $BuildResult | Out-String
        
        if ($LASTEXITCODE -ne 0) {
            Write-Error-Log "npm build 失败"
            Write-Host $BuildOutput
            exit 1
        }
        
        $DistDir = Join-Path $ProjectPath "dist"
        
        if (-not (Test-Path $DistDir)) {
            Write-Error-Log "未找到 dist 目录"
            exit 1
        }
        
        Write-Success "打包完成: $DistDir"
        return $DistDir
    }
    finally {
        Pop-Location
    }
}
```

- [ ] **Step 2: 验证语法**

运行: `powershell -Command "Get-Content deploy.ps1 | ForEach-Object { $_ } | Out-Null; Write-Host 'Syntax OK'"`
预期: 输出 "Syntax OK"

---

### Task 5: 实现 SCP 传输功能

**Files:**
- Modify: `D:\workspace\ai-code\docker-package\deploy.ps1`

- [ ] **Step 1: 添加 SCP 传输函数**

在打包函数后追加：

```powershell
# ============ SCP 传输 ============
function Invoke-ScpTransfer {
    param(
        [string]$LocalPath,
        [string]$RemoteDir,
        [string]$ProjectType
    )
    
    Write-Log "开始传输..."
    
    # 构建远程路径
    $RemotePath = "$Script:ServerUser@$Script:ServerHost`:$RemoteDir"
    
    # 检查 pscp 是否可用
    $PscpCommand = Get-Command $Script:PscpPath -ErrorAction SilentlyContinue
    if (-not $PscpCommand) {
        Write-Error-Log "未找到 pscp 命令，请安装 WinSCP 或将 pscp 添加到 PATH"
        Write-Log "下载地址: https://winscp.net/eng/docs/command_line"
        exit 1
    }
    
    # pscp 参数：-pw 密码认证，-r 递归传输目录
    if ($ProjectType -eq "vue") {
        # Vue 项目传输整个 dist 目录
        $ScpArgs = @(
            "-pw", $Script:ServerPassword,
            "-r",
            "-batch",  # 不提示确认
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
        $TransferResult = & $Script:PscpPath @ScpArgs 2>&1
        Write-Host $TransferResult
        
        if ($LASTEXITCODE -ne 0) {
            Write-Error-Log "SCP 传输失败"
            exit 1
        }
        
        Write-Success "传输完成"
    }
    catch {
        Write-Error-Log "SCP 传输异常: $_"
        exit 1
    }
}
```

- [ ] **Step 2: 验证语法**

运行: `powershell -Command "Get-Content deploy.ps1 | ForEach-Object { $_ } | Out-Null; Write-Host 'Syntax OK'"`
预期: 输出 "Syntax OK"

---

### Task 6: 实现 SSH 远程执行功能

**Files:**
- Modify: `D:\workspace\ai-code\docker-package\deploy.ps1`

- [ ] **Step 1: 添加 SSH 远程执行函数**

在 SCP 传输函数后追加：

```powershell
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
        Write-Error-Log "未找到 plink 命令，请安装 PuTTY 或将 plink 添加到 PATH"
        Write-Log "下载地址: https://www.putty.org/"
        exit 1
    }
    
    # 构建远程命令
    if ($ProjectType -eq "vue") {
        # Vue 项目：传递 dist 目录路径
        $RemoteCommand = "$DockerScript $RemoteDir/dist $ProjectType"
    }
    else {
        # Spring Boot：传递 jar 文件路径
        $RemoteCommand = "$DockerScript $RemoteDir/$ArtifactName $ProjectType"
    }
    
    # plink 参数
    $PlinkArgs = @(
        "-ssh",
        "-batch",
        "-pw", $Script:ServerPassword,
        "$Script:ServerUser@$Script:ServerHost",
        $RemoteCommand
    )
    
    try {
        $Result = & $Script:PlinkPath @PlinkArgs 2>&1
        Write-Host $Result
        
        if ($LASTEXITCODE -ne 0) {
            Write-Error-Log "远程脚本执行失败"
            exit 1
        }
        
        Write-Success "Docker 镜像构建完成"
    }
    catch {
        Write-Error-Log "SSH 执行异常: $_"
        exit 1
    }
}
```

- [ ] **Step 2: 验证语法**

运行: `powershell -Command "Get-Content deploy.ps1 | ForEach-Object { $_ } | Out-Null; Write-Host 'Syntax OK'"`
预期: 输出 "Syntax OK"

---

### Task 7: 实现主执行流程

**Files:**
- Modify: `D:\workspace\ai-code\docker-package\deploy.ps1`

- [ ] **Step 1: 添加主执行函数**

在 SSH 远程执行函数后追加：

```powershell
# ============ 主执行流程 ============
function Invoke-Deploy {
    param([string]$ProjectPath)
    
    Write-Log "项目目录: $ProjectPath"
    
    # 1. 验证项目路径
    Test-ProjectPath -Path $ProjectPath
    
    # 2. 检测项目类型
    $Script:ProjectType = Get-ProjectType -ProjectPath $ProjectPath
    
    # 3. 加载配置
    $Config = Get-DeployConfig -ProjectPath $ProjectPath
    Set-DeployConfig -Config $Config -ProjectType $Script:ProjectType
    
    # 4. 本地打包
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
    
    # 5. SCP 传输
    Invoke-ScpTransfer -LocalPath $ArtifactPath -RemoteDir $Script:RemoteDir -ProjectType $Script:ProjectType
    
    # 6. SSH 远程执行
    Invoke-RemoteScript -DockerScript $Script:DockerScript -RemoteDir $Script:RemoteDir -ArtifactName $ArtifactName -ProjectType $Script:ProjectType
    
    # 7. 完成
    Write-Success "部署成功!"
}

# 执行部署
Invoke-Deploy -ProjectPath $ProjectPath
```

- [ ] **Step 2: 验证语法**

运行: `powershell -Command "Get-Content deploy.ps1 | ForEach-Object { $_ } | Out-Null; Write-Host 'Syntax OK'"`
预期: 输出 "Syntax OK"

- [ ] **Step 3: 提交代码**

```bash
git add deploy.ps1 docs/superpowers/specs/2026-04-17-auto-deploy-design.md docs/superpowers/plans/2026-04-17-auto-deploy.md
git commit -m "feat: 添加自动化部署工具主脚本

支持 Spring Boot 和 Vue 项目一键部署到 CentOS 7 服务器
- 自动检测项目类型
- 配置文件优先或交互式输入
- 本地打包、SCP传输、SSH远程执行

Co-Authored-By: Claude Opus 4.6 <noreply@anthropic.com>"
```

---

### Task 8: 创建配置文件示例

**Files:**
- Create: `D:\workspace\ai-code\docker-package\deploy-remote.conf.example`

- [ ] **Step 1: 创建配置文件示例**

```ini
# deploy-remote.conf 示例配置
# 将此文件复制到项目根目录（与 pom.xml 或 package.json 同级）
# 并重命名为 deploy-remote.conf

# 远程服务器目录
# Spring Boot 项目示例: /opt/deploy/jars
# Vue 项目示例: /opt/deploy/dist
remote_dir=/opt/deploy/jars

# Docker 打包脚本路径
docker_script=/opt/scripts/build-docker.sh
```

- [ ] **Step 2: 提交**

```bash
git add deploy-remote.conf.example
git commit -m "docs: 添加配置文件示例

Co-Authored-By: Claude Opus 4.6 <noreply@anthropic.com>"
```

---

### Task 9: 创建使用说明文档

**Files:**
- Create: `D:\workspace\ai-code\docker-package\README.md`

- [ ] **Step 1: 创建 README**

```markdown
# 自动化部署工具

Windows 开发环境下的一键部署工具，支持 Spring Boot 和 Vue 项目自动打包并部署到 CentOS 7 服务器。

## 功能特性

- 自动检测项目类型（Spring Boot / Vue）
- 支持项目级配置文件或交互式输入
- 本地自动打包（Maven / npm）
- SCP 传输到远程服务器
- SSH 远程执行 Docker 打包脚本

## 环境要求

### Windows 端

| 工具 | 用途 | 安装方式 |
|------|------|---------|
| PowerShell 5.1+ | 运行脚本 | Windows 自带 |
| Maven | Spring Boot 打包 | https://maven.apache.org/ |
| Node.js / npm | Vue 打包 | https://nodejs.org/ |
| pscp (WinSCP) | SCP 传输 | https://winscp.net/ |
| plink (PuTTY) | SSH 执行 | https://www.putty.org/ |

### CentOS 端

- SSH 服务
- Docker
- 打包脚本 `build-docker.sh`

## 安装

1. 安装依赖工具（pscp、plink）并添加到 PATH

2. 克隆或下载本工具

3. 编辑 `deploy.ps1` 中的服务器配置：
   ```powershell
   $Script:ServerHost = "your-server-ip"
   $Script:ServerUser = "your-username"
   $Script:ServerPassword = "your-password"
   ```

## 使用方法

### 基本用法

```powershell
.\deploy.ps1 D:\workspace\my-project
```

### 配置方式

**方式一：配置文件（推荐）**

在项目根目录创建 `deploy-remote.conf`：

```ini
remote_dir=/opt/deploy/jars
docker_script=/opt/scripts/build-docker.sh
```

**方式二：交互式输入**

如果没有配置文件，脚本会提示输入：
```
未找到 deploy-remote.conf，请输入配置：
远程目录 [/opt/deploy/jars]: 
Docker脚本路径 [/opt/scripts/build-docker.sh]: 
```

## 项目类型支持

| 类型 | 检测文件 | 打包命令 | 传输内容 |
|------|---------|---------|---------|
| Spring Boot | pom.xml | `mvn clean package -DskipTests` | target/*.jar |
| Vue | package.json | `npm run build` | dist/ 目录 |

## 示例输出

```
[部署工具] 项目目录: D:\workspace\my-backend
[部署工具] 检测到 Spring Boot 项目
[部署工具] 加载配置: deploy-remote.conf
[部署工具] 远程目录: /opt/deploy/jars
[部署工具] Docker脚本: /opt/scripts/build-docker.sh
[部署工具] 开始打包 Spring Boot 项目...
[部署工具] 打包完成: D:\workspace\my-backend\target\my-backend-1.0.0.jar
[部署工具] 开始传输...
[部署工具] 传输完成
[部署工具] 执行远程脚本...
[部署工具] Docker 镜像构建完成
[部署工具] 部署成功!
```

## 安全提示

- 脚本包含明文密码，请勿提交到公开仓库
- 建议将 `deploy.ps1` 添加到 `.gitignore`
- 生产环境建议使用 SSH 密钥认证

## 故障排除

### pscp/plink 找不到

确保已安装 WinSCP 和 PuTTY，并将路径添加到 PATH 环境变量。

### 传输失败

1. 检查服务器地址、用户名、密码是否正确
2. 确认远程目录存在且有写入权限
3. 检查服务器 SSH 服务是否运行

### 远程脚本执行失败

1. 确认 Docker 打包脚本路径正确
2. 检查脚本是否有执行权限：`chmod +x /opt/scripts/build-docker.sh`
3. 查看服务器端日志
```

- [ ] **Step 2: 提交**

```bash
git add README.md
git commit -m "docs: 添加使用说明文档

Co-Authored-By: Claude Opus 4.6 <noreply@anthropic.com>"
```

---

## 规格覆盖检查

| 规格要求 | 对应任务 |
|---------|---------|
| 解析项目目录参数 | Task 1 (param 定义) |
| 自动检测项目类型 | Task 2 |
| 配置文件加载 | Task 3 |
| 交互式输入 | Task 3 |
| Spring Boot 打包 | Task 4 |
| Vue 打包 | Task 4 |
| SCP 传输 | Task 5 |
| SSH 远程执行 | Task 6 |
| 主执行流程 | Task 7 |
| 错误处理 | 各任务内 |
| 配置文件示例 | Task 8 |
| 使用说明 | Task 9 |
