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
- ✅ 完善的错误处理和日志输出

## 环境要求

### Windows 端（开发机）

| 软件 | 用途 | 必需 | 下载地址 |
|------|------|------|----------|
| PowerShell 5.1+ | 运行脚本 | ✅ | Windows 自带 |
| pscp (WinSCP) | SCP 文件传输 | ✅ | https://winscp.net/eng/download.php |
| plink (PuTTY) | SSH 远程执行 | ✅ | https://www.putty.org/ |
| Maven | Spring Boot 打包 | 按需 | https://maven.apache.org/download.cgi |
| Node.js / npm | Vue 打包 | 按需 | https://nodejs.org/ |

### CentOS 端（服务器）

| 组件 | 用途 | 版本要求 |
|------|------|----------|
| SSH 服务 | 远程连接 | OpenSSH 7+ |
| Docker | 容器运行时 | 20.10+ |
| build-docker.sh | Docker 打包脚本 | 需自行准备 |

## 安装配置

### 第一步：下载工具

下载 `pscp.exe` 和 `plink.exe`：

```
pscp 下载: https://winscp.net/eng/download.php
plink 下载: https://www.chiark.greenend.org.uk/~sgtatham/putty/latest.html
```

### 第二步：配置 PATH 环境变量

**方法一：通过 GUI 配置**

1. 右键「此电脑」→「属性」
2. 点击「高级系统设置」
3. 点击「环境变量」
4. 在「系统变量」中找到 `Path`，点击「编辑」
5. 点击「新建」，添加以下路径：
   - `C:\Program Files\PuTTY`
   - `C:\Program Files (x86)\WinSCP`
6. 点击「确定」保存

**方法二：通过 PowerShell 配置（需管理员权限）**

```powershell
# 查看当前 PATH
$env:Path

# 添加新路径（永久生效）
[Environment]::SetEnvironmentVariable(
    "Path",
    [Environment]::GetEnvironmentVariable("Path", "User") + ";C:\Program Files\PuTTY;C:\Program Files (x86)\WinSCP",
    "User"
)
```

### 第三步：验证安装

打开新的 PowerShell 窗口，执行以下命令验证：

```powershell
# 验证 pscp
pscp -V
# 预期输出: pscp: Release 0.xx

# 验证 plink
plink -V
# 预期输出: plink: Release 0.xx

# 验证 Maven（Spring Boot 项目需要）
mvn -version
# 预期输出: Apache Maven 3.x.x

# 验证 Node.js（Vue 项目需要）
npm -v
# 预期输出: x.x.x
```

### 第四步：配置脚本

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

### 第五步：首次 SSH 连接

首次连接服务器时需要确认主机密钥：

```powershell
# 手动连接一次，输入 y 确认
plink -ssh root@192.168.1.100

# 或者使用以下命令自动接受
echo y | plink -ssh root@192.168.1.100 -pw your-password "exit"
```

## 使用方法

### 基本用法

```powershell
# 部署 Spring Boot 项目
.\deploy.ps1 D:\workspace\my-backend

# 部署 Vue 项目
.\deploy.ps1 D:\workspace\my-frontend
```

### 执行流程

```
1. 检测项目类型（pom.xml 或 package.json）
2. 加载配置（配置文件或交互式输入）
3. 执行本地打包
4. 创建远程目录
5. SCP 传输文件
6. SSH 执行 Docker 打包脚本
7. 输出结果
```

### 示例输出

```
[部署工具] 项目目录: D:\workspace\my-backend
[部署工具] 检测到 Spring Boot 项目
[部署工具] 加载配置: deploy-remote.conf
[部署工具] 远程目录: /opt/deploy/jars (配置文件)
[部署工具] Docker脚本: /opt/scripts/build-docker.sh (配置文件)
[部署工具] 开始打包 Spring Boot 项目...
[部署工具] 打包完成: D:\workspace\my-backend\target\my-backend-1.0.0.jar
[部署工具] 开始传输...
[部署工具] 创建远程目录: /opt/deploy/jars
my-backend-1.0.0.jar                     100%   45MB   2.3MB/s   00:20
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
│ SCP 传输 jar    │
│ 到远程目录      │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ SSH 执行        │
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
│ SCP 传输 dist   │
│ 目录到远程      │
│ (递归传输)      │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│ SSH 执行        │
│ build-docker.sh │
│ <dist路径> vue  │
└─────────────────┘
```

## 故障排除

### 常见问题

#### 1. pscp/plink 命令找不到

**错误信息：**
```
[部署工具] 错误: 未找到 pscp 命令，请安装 WinSCP 或将 pscp 添加到 PATH
```

**解决方案：**
- 确认已安装 WinSCP 和 PuTTY
- 确认安装路径已添加到 PATH 环境变量
- 重新打开 PowerShell 窗口使 PATH 生效

#### 2. 首次 SSH 连接失败

**错误信息：**
```
The server's host key is not cached in the registry
```

**解决方案：**
```powershell
# 手动连接一次并确认
plink -ssh root@192.168.1.100
# 输入 y 接受主机密钥
```

#### 3. SCP 传输失败

**可能原因：**
- 服务器地址、用户名或密码错误
- 远程目录权限不足
- SSH 服务未运行
- 防火墙阻止连接

**排查步骤：**
```powershell
# 测试 SSH 连接
plink -ssh -pw your-password root@192.168.1.100 "echo connection ok"

# 测试目录权限
plink -ssh -pw your-password root@192.168.1.100 "mkdir -p /opt/deploy/jars && echo ok"
```

#### 4. Maven 打包失败

**错误信息：**
```
[部署工具] 错误: 未找到 mvn 命令
```

**解决方案：**
- 安装 Maven 并配置 PATH
- 或在 IDE 中配置 Maven 路径

#### 5. npm build 失败

**可能原因：**
- 未执行 `npm install`
- package.json 中缺少 build 脚本

**解决方案：**
```powershell
cd D:\workspace\my-frontend
npm install
npm run build  # 测试是否能正常构建
```

#### 6. 远程脚本执行失败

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
.\deploy.ps1 D:\workspace\my-project 2>&1 | Tee-Object deploy.log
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
   - 生成密钥对：`puttygen`
   - 将公钥添加到服务器：`~/.ssh/authorized_keys`
   - 使用私钥认证，避免密码明文存储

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

## 更新日志

### v1.0.0 (2026-04-17)

- 初始版本
- 支持 Spring Boot 和 Vue 项目
- 配置文件和交互式输入
- 自动创建远程目录
- 完善的错误处理

## 许可证

MIT License
