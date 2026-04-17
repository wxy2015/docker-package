# 自动化部署工具

Windows 开发环境下的一键部署工具，支持 Spring Boot 和 Vue 项目自动打包并部署到 CentOS 7 服务器。

## 目录

- [功能特性](#功能特性)
- [环境要求](#环境要求)
- [安装配置](#安装配置)
- [使用方法](#使用方法)
- [配置文件](#配置文件)
- [工作流程](#工作流程)
- [故障排除](#故障排除)
- [安全提示](#安全提示)

## 功能特性

- ✅ 自动检测项目类型（Spring Boot / Vue）
- ✅ 支持项目级配置文件或交互式输入
- ✅ 本地自动打包（Maven / npm）
- ✅ SCP 传输到远程服务器
- ✅ SSH 远程执行 Docker 打包脚本
- ✅ 自动创建远程目录
- ✅ **自动检测并安装依赖模块**
- ✅ 完善的错误处理和日志输出

## 环境要求

### Windows 端（开发机）

| 软件 | 用途 | 必需 | 下载地址 |
|------|------|------|----------|
| PowerShell 5.1+ | 运行脚本 | ✅ | Windows 自带 |
| Posh-SSH | SSH/SCP 传输 | ✅ | 自动安装（见下方说明） |
| Maven | Spring Boot 打包 | 按需 | https://maven.apache.org/download.cgi |
| Node.js / npm | Vue 打包 | 按需 | https://nodejs.org/ |

### CentOS 端（服务器）

| 组件 | 用途 | 版本要求 |
|------|------|----------|
| SSH 服务 | 远程连接 | OpenSSH 7+ |
| Docker | 容器运行时 | 20.10+ |
| build-docker.sh | Docker 打包脚本 | 需自行准备 |

## 安装配置

### 第一步：安装 Posh-SSH（可选）

脚本会在首次运行时自动检测并安装 Posh-SSH。如需手动安装：

```powershell
# 安装 Posh-SSH 模块
Install-Module -Name Posh-SSH -Repository PSGallery -Force -Scope CurrentUser
```

**如果遇到 NuGet 提示，输入 Y 确认即可。**

### 第二步：验证安装

```powershell
# 验证 Posh-SSH
Get-Module -ListAvailable -Name Posh-SSH
# 预期输出: ModuleType Version    Name
#          Manifest  3.x.x      Posh-SSH

# 验证 Maven（Spring Boot 项目需要）
mvn -version

# 验证 Node.js（Vue 项目需要）
npm -v
```

### 第三步：配置脚本

编辑 `deploy.ps1` 文件，修改服务器配置：

```powershell
# ============ 服务器配置 ============
$Script:ServerHost = "192.168.1.100"      # 服务器 IP 地址
$Script:ServerUser = "root"                # SSH 用户名
$Script:ServerPassword = "your-password"   # SSH 密码

# ============ 默认配置 ============
$Script:DefaultRemoteDir = "/opt/deploy/jars"           # 默认远程目录
$Script:DefaultDockerScript = "/opt/scripts/build-docker.sh"  # Docker 脚本路径
```

### 第四步：测试 SSH 连接

```powershell
# 测试 SSH 连接（使用 Posh-SSH）
$Password = ConvertTo-SecureString "your-password" -AsPlainText -Force
$Credential = New-Object System.Management.Automation.PSCredential("root", $Password)
New-SSHSession -ComputerName "192.168.1.100" -Credential $Credential -AcceptKey
```

## 使用方法

### 基本用法

```powershell
# 部署 Spring Boot 项目
.\deploy.ps1 D:\workspace\my-backend

# 部署 Vue 项目
.\deploy.ps1 D:\workspace\my-frontend
```

### 首次运行

首次运行时，脚本会自动检测依赖：

```
[部署工具] 检查依赖...
[部署工具] 警告: 未安装 Posh-SSH 模块
[部署工具] 正在自动安装 Posh-SSH...
[部署工具] 安装 NuGet 提供程序...
[部署工具] Posh-SSH 安装完成
[部署工具] 依赖检查通过
```

### 执行流程

```
1. 检查并安装依赖（Posh-SSH）
2. 建立 SSH 连接
3. 检测项目类型（pom.xml 或 package.json）
4. 加载配置（配置文件或交互式输入）
5. 执行本地打包
6. 创建远程目录
7. SCP 传输文件
8. SSH 执行 Docker 打包脚本
9. 关闭 SSH 连接
```

### 示例输出

```
[部署工具] 项目目录: D:\workspace\my-backend
[部署工具] 检查依赖...
[部署工具] Posh-SSH 已安装 (版本: 3.0.0)
[部署工具] 依赖检查通过
[部署工具] 建立 SSH 连接: 192.168.1.100
[部署工具] SSH 连接成功
[部署工具] 检测到 Spring Boot 项目
[部署工具] 加载配置: deploy-remote.conf
[部署工具] 远程目录: /opt/deploy/jars (配置文件)
[部署工具] Docker脚本: /opt/scripts/build-docker.sh (配置文件)
[部署工具] 开始打包 Spring Boot 项目...
[部署工具] 打包完成: D:\workspace\my-backend\target\my-backend-1.0.0.jar
[部署工具] 开始传输...
[部署工具] 创建远程目录: /opt/deploy/jars
[部署工具] 传输文件: D:\workspace\my-backend\target\my-backend-1.0.0.jar -> /opt/deploy/jars
[部署工具] 传输完成
[部署工具] 执行远程脚本...
[部署工具] 远程命令: /opt/scripts/build-docker.sh /opt/deploy/jars/my-backend-1.0.0.jar springboot
[部署工具] Docker 镜像构建完成
[部署工具] 部署成功!
```

## 配置文件

### 配置文件格式

在项目根目录（与 `pom.xml` 或 `package.json` 同级）创建 `deploy-remote.conf`：

```ini
# 部署配置文件

# 远程服务器目录
# Spring Boot 项目示例: /opt/deploy/jars
# Vue 项目示例: /opt/deploy/dist
remote_dir=/opt/deploy/jars

# Docker 打包脚本路径
docker_script=/opt/scripts/build-docker.sh
```

### 配置优先级

```
1. 项目目录下的 deploy-remote.conf → 存在则加载
2. 不存在 → 交互式输入（提供默认值）
```

### 配置示例

**Spring Boot 项目：**
```ini
remote_dir=/opt/deploy/jars
docker_script=/opt/scripts/build-docker.sh
```

**Vue 项目：**
```ini
remote_dir=/opt/deploy/dist
docker_script=/opt/scripts/build-docker.sh
```

## 工作流程

### Spring Boot 项目

```
┌─────────────────┐
│   pom.xml 存在   │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ mvn clean       │
│ package         │
│ -DskipTests     │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ target/*.jar    │
│ (排除 original) │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ Set-SCPFile     │
│ 传输 jar 文件   │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ Invoke-SSHCommand    │
│ build-docker.sh │
│ <jar路径>       │
│ springboot      │
└─────────────────┘
```

### Vue 项目

```
┌─────────────────┐
│ package.json    │
│ 存在            │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ npm run build   │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ dist/ 目录      │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ Set-SCPFolder   │
│ 传输整个目录    │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ Invoke-SSHCommand    │
│ build-docker.sh │
│ <dist路径> vue  │
└─────────────────┘
```

## 故障排除

### 常见问题

#### 1. Posh-SSH 安装失败

**错误信息：**
```
Install-Module : 无法解析程序包源
```

**解决方案：**
```powershell
# 方法一：手动注册 PSGallery
Register-PSRepository -Default

# 方法二：设置 PSGallery 为受信任
Set-PSRepository -Name PSGallery -InstallationPolicy Trusted

# 重新安装
Install-Module -Name Posh-SSH -Repository PSGallery -Force
```

#### 2. NuGet 提供程序缺失

**错误信息：**
```
NuGet 提供程序不可用
```

**解决方案：**
```powershell
Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force
```

#### 3. SSH 连接失败

**错误信息：**
```
[部署工具] 错误: SSH 连接失败
```

**排查步骤：**
```powershell
# 手动测试连接
$Password = ConvertTo-SecureString "your-password" -AsPlainText -Force
$Credential = New-Object System.Management.Automation.PSCredential("root", $Password)
New-SSHSession -ComputerName "192.168.1.100" -Credential $Credential -AcceptKey -Verbose
```

**可能原因：**
- 服务器地址错误
- 用户名或密码错误
- SSH 服务未运行（检查：`systemctl status sshd`）
- 防火墙阻止 22 端口

#### 4. SCP 传输失败

**错误信息：**
```
[部署工具] 错误: SCP 传输失败
```

**解决方案：**
```powershell
# 检查远程目录权限
Invoke-SSHCommand -SessionId 0 -Command "ls -la /opt/deploy"

# 手动创建目录
Invoke-SSHCommand -SessionId 0 -Command "mkdir -p /opt/deploy/jars && chmod 755 /opt/deploy/jars"
```

#### 5. Maven 打包失败

**错误信息：**
```
[部署工具] 错误: 未找到 mvn 命令
```

**解决方案：**
- 安装 Maven 并配置 PATH
- 或在 IDE 中配置 Maven 路径

#### 6. npm build 失败

**可能原因：**
- 未执行 `npm install`
- package.json 中缺少 build 脚本

**解决方案：**
```powershell
cd D:\workspace\my-frontend
npm install
npm run build  # 测试是否能正常构建
```

#### 7. 远程脚本执行失败

**错误信息：**
```
[部署工具] 错误: 远程脚本执行失败 (退出码: 127)
```

**解决方案：**
- 检查脚本路径是否正确
- 检查脚本是否有执行权限：`chmod +x /opt/scripts/build-docker.sh`
- 手动测试脚本：`/opt/scripts/build-docker.sh /opt/deploy/jars/app.jar springboot`

### 调试模式

如需查看详细输出，可直接在 PowerShell 中运行：

```powershell
# 显示所有输出
.\deploy.ps1 D:\workspace\my-project -Verbose 2>&1 | Tee-Object deploy.log
```

### 查看现有 SSH 会话

```powershell
# 列出所有会话
Get-SSHSession

# 移除所有会话
Get-SSHSession | Remove-SSHSession
```

## 安全提示

### 密码安全

⚠️ **重要：** 脚本中包含明文密码，请采取以下措施：

1. **不要提交到公开仓库**
   ```bash
   # 添加到 .gitignore
   echo "deploy.ps1" >> .gitignore
   ```

2. **限制文件权限**
   ```powershell
   # 仅当前用户可访问
   icacls deploy.ps1 /inheritance:r /grant:r "$env:USERNAME:(R,W)"
   ```

3. **生产环境建议使用 SSH 密钥认证**
   ```powershell
   # 生成密钥对
   ssh-keygen -t rsa -b 4096

   # 将公钥复制到服务器
   type $env:USERPROFILE\.ssh\id_rsa.pub | ssh root@192.168.1.100 "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys"

   # 修改脚本使用密钥（替换密码部分）
   $KeyFile = "$env:USERPROFILE\.ssh\id_rsa"
   New-SSHSession -ComputerName $ServerHost -KeyFile $KeyFile
   ```

### 网络安全

- 建议在可信网络环境中使用
- 考虑使用 VPN 或跳板机
- 定期更换服务器密码

## 文件结构

```
D:\workspace\ai-code\docker-package\
├── deploy.ps1                  # 主脚本
├── deploy-remote.conf.example  # 配置文件示例
└── README.md                   # 本文档

# 项目目录示例
D:\workspace\my-project\
├── pom.xml 或 package.json
└── deploy-remote.conf          # 项目配置（可选）
```

## 远程脚本示例

服务器端的 `build-docker.sh` 脚本示例：

```bash
#!/bin/bash

ARTIFACT_PATH=$1
PROJECT_TYPE=$2

echo "构建参数: $ARTIFACT_PATH, 类型: $PROJECT_TYPE"

if [ "$PROJECT_TYPE" = "springboot" ]; then
    # Spring Boot Docker 构建
    JAR_NAME=$(basename "$ARTIFACT_PATH")
    docker build -t myapp:latest - <<EOF
FROM openjdk:11-jre-slim
COPY $ARTIFACT_PATH /app.jar
ENTRYPOINT ["java", "-jar", "/app.jar"]
EOF
elif [ "$PROJECT_TYPE" = "vue" ]; then
    # Vue Docker 构建
    docker build -t myapp-frontend:latest - <<EOF
FROM nginx:alpine
COPY $ARTIFACT_PATH /usr/share/nginx/html/
EOF
fi

echo "Docker 镜像构建完成"
```

## Posh-SSH 常用命令参考

```powershell
# 创建 SSH 会话
New-SSHSession -ComputerName "192.168.1.100" -Credential $Credential -AcceptKey

# 执行远程命令
Invoke-SSHCommand -SessionId 0 -Command "ls -la /opt"

# 上传单个文件
Set-SCPFile -ComputerName "192.168.1.100" -Credential $Credential -LocalFile "app.jar" -RemotePath "/opt/deploy"

# 上传整个目录
Set-SCPFolder -ComputerName "192.168.1.100" -Credential $Credential -LocalFolder "dist" -RemoteFolder "/opt/deploy/dist"

# 下载文件
Get-SCPFile -ComputerName "192.168.1.100" -Credential $Credential -RemoteFile "/var/log/app.log" -LocalFile "app.log"

# 查看会话
Get-SSHSession

# 关闭会话
Remove-SSHSession -SessionId 0
```

## 更新日志

### v1.1.0 (2026-04-17)

- 改用 Posh-SSH 替代 pscp/plink
- 添加依赖自动检测和安装
- 无需额外下载可执行文件

### v1.0.0 (2026-04-17)

- 初始版本
- 支持 Spring Boot 和 Vue 项目
- 配置文件和交互式输入
- 自动创建远程目录
- 完善的错误处理

## 许可证

MIT License
