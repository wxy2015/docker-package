# 自动化部署工具设计文档

## 概述

Windows 开发环境下的自动化打包部署工具，支持 Spring Boot 和 Vue 项目一键部署到 CentOS 7 服务器。

## 架构

```
┌─────────────────┐      ┌──────────────────┐      ┌─────────────────┐
│  Windows 开发机  │      │     网络传输      │      │  CentOS 7 服务器 │
├─────────────────┤      ├──────────────────┤      ├─────────────────┤
│ deploy.ps1      │ ──── │ SCP (密码认证)    │ ──── │ /opt/deploy/    │
│ 项目目录        │      │                  │      │ build-docker.sh │
│  - pom.xml      │      │ SSH 远程执行      │ ──── │ Docker 镜像构建  │
│  - package.json │      │                  │      │                 │
│  - deploy-remote.conf │ │                  │      │                 │
└─────────────────┘      └──────────────────┘      └─────────────────┘
```

## 文件结构

```
D:\workspace\deploy-tool\
├── deploy.ps1          # 主脚本
└── README.md           # 使用说明

# 每个项目目录下（可选）
D:\workspace\my-project\
├── pom.xml 或 package.json
└── deploy-remote.conf  # 项目级部署配置
```

## 配置逻辑

### 优先级

```
1. 项目目录下的 deploy-remote.conf → 存在则加载
2. 不存在 → 交互式输入
```

### deploy-remote.conf 格式

放置于项目根目录（与 pom.xml 或 package.json 同级）：

```ini
# 远程服务器目录
remote_dir=/opt/deploy/jars

# Docker 打包脚本路径
docker_script=/opt/scripts/build-docker.sh
```

### 交互式输入

当 `deploy-remote.conf` 不存在时，脚本提示：

```
未找到 deploy-remote.conf，请输入配置：
远程目录 [/opt/deploy/jars]: _
Docker脚本路径 [/opt/scripts/build-docker.sh]: _
```

括号内为默认值，直接回车使用默认值。

## 主脚本 deploy.ps1

### 内置配置

```powershell
# ============ 服务器配置 ============
$ServerHost = "192.168.1.100"
$ServerUser = "root"
$ServerPassword = "your-password"

# ============ 默认配置（交互式输入的默认值）============
$DefaultRemoteDir = "/opt/deploy/jars"
$DefaultDockerScript = "/opt/scripts/build-docker.sh"
# ====================================
```

### 核心流程

```
1. 解析项目目录参数
2. 自动检测项目类型
   - 存在 pom.xml → Spring Boot
   - 存在 package.json 且无 pom.xml → Vue
   - 都没有 → 报错退出
3. 加载配置
   - 检查项目目录下 deploy-remote.conf
   - 存在 → 解析配置
   - 不存在 → 交互式输入
4. 本地打包
   - Spring Boot: mvn clean package -DskipTests
   - Vue: npm run build
5. SCP 传输到远程服务器
6. SSH 远程执行 Docker 打包脚本
7. 输出结果
```

### 项目类型处理

| 项目类型 | 检测文件 | 打包命令 | 打包产物 | 传输方式 |
|---------|---------|---------|---------|---------|
| Spring Boot | pom.xml | `mvn clean package -DskipTests` | `target/*.jar` | 传输 jar 文件 |
| Vue | package.json | `npm run build` | `dist/` 目录 | 传输整个目录 |

## 使用方式

```powershell
# 部署 Spring Boot 项目
.\deploy.ps1 D:\workspace\my-backend

# 部署 Vue 项目
.\deploy.ps1 D:\workspace\my-frontend
```

## 依赖

### Windows 端

- PowerShell 5.1+
- Maven（Spring Boot 项目）
- Node.js / npm（Vue 项目）
- WinSCP 或 pscp（SCP 传输，密码认证）
- PuTTY / plink（SSH 远程执行）

### CentOS 端

- SSH 服务
- Docker
- build-docker.sh 脚本

## 错误处理

| 场景 | 处理方式 |
|------|---------|
| 项目目录不存在 | 报错退出 |
| 无法识别项目类型 | 报错退出 |
| 打包失败 | 报错退出，显示错误信息 |
| SCP 传输失败 | 报错退出，显示错误信息 |
| SSH 执行失败 | 报错退出，显示错误信息 |

## 示例输出

```
[部署工具] 项目目录: D:\workspace\my-backend
[部署工具] 检测到 Spring Boot 项目
[部署工具] 加载配置: deploy-remote.conf
[部署工具] 开始打包...
[INFO] BUILD SUCCESS
[部署工具] 打包完成: target/my-backend-1.0.0.jar
[部署工具] 开始传输...
my-backend-1.0.0.jar                     100%   45MB   2.3MB/s   00:20
[部署工具] 传输完成
[部署工具] 执行远程脚本...
[部署工具] Docker 镜像构建完成: my-backend:1.0.0
[部署工具] 部署成功!
```

## 安全注意事项

- 脚本包含明文密码，请勿提交到公开仓库
- 建议将 `deploy.ps1` 添加到 `.gitignore`
- 或考虑后续升级为 SSH 密钥认证
