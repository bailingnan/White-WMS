# 在 IDEA 调试 White-WMS 的 13 个应用

Docker Desktop 运行 MySQL、Redis、Nacos、MinIO、Seata、RabbitMQ、Kafka 和 RocketMQ（NameServer、Broker 各一个容器）。所有项目内的 Java 应用都在 Windows 上运行，代码、断点和进程由 IDEA 管理。

## 1. 启动中间件

启动 Docker Desktop，使用 Linux 容器。以下 PowerShell 命令均从后端仓库根目录执行。

```powershell
cd C:\Code\IdeaProjects\WMS\White-WMS
.\script\docker\local.ps1
```

首次运行会拉取镜像。等到输出 `Infrastructure ready` 再启动 Java。脚本可重复运行，只操作 [docker-compose.local.yml](../docker-compose.local.yml) 的 `white-wms-local` 项目。请勿同时启动旁边的部署版 `docker-compose.yml`，它也会占用业务端口。

直接使用 Compose 时执行以下命令，确认 9 个常驻容器均为 `healthy`，4 个名字以 `-init` 结尾的任务均为 `Exited (0)`。直接使用 `up --wait` 可能把成功退出的初始化任务判为失败。

```powershell
docker compose -f script/docker/docker-compose.local.yml up -d
docker compose -f script/docker/docker-compose.local.yml ps -a
```

## 2. 在 IDEA 中分两组 Debug

1. 用 IntelliJ IDEA 打开 **White-WMS** 后端根目录，导入根 `pom.xml`。Project SDK 和 Maven Runner 均使用 **JDK 25**，Maven 选 Wrapper，Profiles 勾选 `dev`。点击 Maven 面板的 Reload All Maven Projects，等待依赖导入完毕。
2. 执行 **Build → Build Project**。如果使用命令行预编译，可在设置好 `JAVA_HOME` 后执行 `.\mvnw.cmd -Pdev -DskipTests package`。请保持 Maven 资源过滤生效，它会将 `@nacos.server@` 等占位符替换为开发环境值。
3. 在右上角运行配置列表展开 **WMS Local**，选择 **WMS 1 - 基础服务**，按 **Shift+F9**。等待 5 个应用输出启动成功，特别是两个 Snail 服务端和 system。
4. 选择 **WMS 2 - 应用与示例**，再次按 **Shift+F9**。这组启动另外 8 个应用。两个组内部均为并行启动。在 **Services** 窗口（Alt+8）可单独停止、重新调试和查看日志。

要调试单个服务，选择同一文件夹下的 `WMS ruoyi-*` 配置。原有的无前缀 `ruoyi-*` Docker 配置用于构建镜像。直接点启动类旁边的绿色按钮会跳过共享配置里的 [idea.yml](idea.yml)，可能造成 Dubbo 端口冲突或 SnailJob 注册失败。

| 组 | IDEA 配置 | 启动类 | HTTP 端口 | 额外监听端口 |
|---|---|---|---:|---|
| 1 | WMS ruoyi-system | RuoYiSystemApplication | 9201 | Dubbo 39201 |
| 1 | WMS ruoyi-resource | RuoYiResourceApplication | 9204 | Dubbo 39204 |
| 1 | WMS ruoyi-snailjob-server | SnailJobServerApplication | 8800 | gRPC 17888 |
| 1 | WMS ruoyi-snailai-server | SnailAiServerApplication | 8900 | gRPC 18888 |
| 1 | WMS ruoyi-monitor | RuoYiMonitorApplication | 9100 | |
| 2 | WMS ruoyi-auth | RuoYiAuthApplication | 9210 | |
| 2 | WMS ruoyi-gateway | RuoYiGatewayApplication | 8080 | |
| 2 | WMS ruoyi-gen | RuoYiGenApplication | 9202 | |
| 2 | WMS ruoyi-job | RuoYiJobApplication | 9203 | gRPC 29203 |
| 2 | WMS ruoyi-workflow | RuoYiWorkflowApplication | 9205 | Dubbo 39205 |
| 2 | WMS ruoyi-ai | RuoYiAiApplication | 9206 | gRPC 29206 |
| 2 | WMS ruoyi-demo | RuoYiDemoApplication | 9401 | |
| 2 | WMS ruoyi-test-mq | RuoYiTestMqApplication | 9402 | |

## 3. 验证和联调

```powershell
.\script\docker\local.ps1 -CheckApps
```

检查脚本查询 Nacos 中 `public / DEFAULT_GROUP` 的健康实例，并访问所有 13 个应用的 `actuator/health` 和网关 `GET /auth/code`。此模式不会重启服务。在 `CaptchaController.getCode()` 打断点后打开 [网关验证码](http://127.0.0.1:8080/auth/code)，即可跟踪网关到认证服务的请求。检查脚本运行时请先放行相关断点。

前端需要时另开终端，进入同级的 `White-WMS-Frontend`，使用 Node.js 22.12+ 或 24 和 pnpm 10 执行以下命令。

```powershell
cd ..\White-WMS-Frontend
pnpm install
pnpm dev
```

打开 Vite 输出的地址，默认是 [http://localhost/](http://localhost/)，初始账号 `admin / admin123`。Vite 会把 `/dev-api` 代理到 8080 网关。业务接口需经网关访问，直接访问微服务端口可能被内部鉴权拒绝。

| 本地入口 | 开发账号或用途 |
|---|---|
| [Nacos](http://127.0.0.1:18080/) | `nacos / nacos`，服务端口 8848，客户端 gRPC 9848 |
| [MinIO](http://127.0.0.1:9001/) | `ruoyi / ruoyi123`，S3 端口 9000，默认桶 `ruoyi` |
| [RabbitMQ](http://127.0.0.1:15672/) | `ruoyi / ruoyi123`，AMQP 5672，含延时交换机插件 |
| [Spring Boot Admin](http://127.0.0.1:9100/) | `ruoyi / 123456` |
| [SnailJob](http://127.0.0.1:8800/snail-job/) | `admin / admin`，选择 Development，组 `ruoyi_group` |
| [SnailAI](http://127.0.0.1:8900/snail-ai/) | `admin / admin123`，模型密钥需另配 |
| MySQL、Redis | `127.0.0.1:3306` 使用 `root / root`，`127.0.0.1:6379` 密码 `ruoyi123` |
| Kafka、RocketMQ | Kafka 9092，NameServer 9876，Broker 10911 和 10909 |
| Seata | 单机 TC `127.0.0.1:8091`，会话和锁存储在 MySQL 的 `ry-seata` 库 |

## Seata 初始化与旧环境升级

新数据卷会通过 [init.sql](init.sql) 自动执行以下脚本。已有数据卷不会重放初始化文件。

| 脚本 | 作用 |
|---|---|
| [ry-seata.sql](../../sql/ry-seata.sql) | 创建 `ry-seata` 库、5 张 TC 表和 4 条分布式锁记录。重复执行保留现有锁。 |
| [seata-at.sql](../../sql/seata-at.sql) | 在当前业务库创建 `undo_log`。system 和 resource 共用 `ry-cloud`，新增 AT 业务库时也要在该库运行此脚本。 |

从文件存储升级前，先停止发起新事务，等待在途事务结束。切换不会迁移文件中的事务记录。保留旧数据卷，按以下步骤升级本机环境。

1. 在运行中的 MySQL 容器执行增量脚本。如果 MySQL 尚未运行，先执行 `docker compose -f script/docker/docker-compose.local.yml up -d mysql` 并等待 MySQL 可连接。缺表时健康检查暂时会失败。

   ```powershell
   $compose = 'script/docker/docker-compose.local.yml'
   docker compose -f $compose exec -T mysql sh -ec 'export MYSQL_PWD="$MYSQL_ROOT_PASSWORD"; mysql -uroot ry-cloud < /wms/sql/seata-at.sql; mysql -uroot < /wms/sql/ry-seata.sql'
   docker compose -f $compose up -d --wait mysql seata-server
   ```

2. 在 Nacos 的 `public / DEFAULT_GROUP / application-common.yml` 中同步[公共配置](../../config/nacos/application-common.yml)的 `seata` 段，保留其他自定义配置。重启已运行的 system、resource 和 auth。

Seata 2.6 镜像使用直连模式。客户端默认启用，应用与 TC 分机部署时通过应用环境变量 `SEATA_TC_ADDR` 指定可达的 `主机:端口`。`config.type` 和 `registry.type` 中的 `file` 控制配置来源和服务发现，事务存储由 [TC 配置](../seata/conf/application.yml)中的 `store` 决定。动态数据源负责 AT 代理，跨服务业务仍需要在入口开启全局事务。

## 初始化、重启与排错

- **数据**　新 MySQL 卷通过 [init.sql](init.sql) 创建 `ry-cloud`、`ry-job`、`ry-ai` 和 `ry-seata`。MinIO 首次建桶时按 `sys_oss_config` 允许匿名下载，RocketMQ 初始化 `test-topic` 和 `transaction-topic`。Compose 端口仅绑定本机回环地址，开发口令和样例数据仅限本地使用。
- **配置**　首次自动初始化 Nacos 管理员并导入 [script/config/nacos](../../config/nacos) 的配置。后续只补缺失项。正常开发可直接在 Nacos 控制台编辑。确需按仓库文件覆盖本地同名配置时，先导出备份，再执行 `docker compose -f script/docker/docker-compose.local.yml run --rm --no-deps nacos-init --overwrite`。
- **本地差异**　共享配置从项目根目录加载 `idea.yml`。Dubbo 提供方用 `3 + HTTP 端口` 拼成独立端口。SnailJob 使用 SQL 中的 `dev` 命名空间，Nacos 仍用 `public`。
- **Windows**　遇到 `CreateProcess error=206`，确认运行配置的 Shorten command line 选 `@argFiles`。若 IDEA 已在后台打开，重新加载磁盘变更或重新打开项目。遇到 `KafkaTemplate` 缺失，重新加载 Maven，让示例模块使用 Boot 4 的 Kafka starter。
- **内存和超时**　每个 IDEA 进程默认使用 512 MB 最大堆并按 2 个处理器分配线程，实际内存还包括元空间、线程栈和直接内存。建议先编译再分组启动，内存紧张时只调试需要的服务。基础登录可用 system、auth、gateway。跨服务断点如超过默认 3 秒，可在本地 `idea.yml` 的 `dubbo` 下增加 `consumer.timeout: 60000`，重启调用方，调试结束后恢复。
- **按功能另配**　上述环境覆盖 13 个应用的启动和默认联调。AI 文档解析依赖 Docling（5100）及 PaddleOCR（8866），模型调用、短信、邮件、第三方登录需要相应服务或凭据。demo 的 ES 和 MQTT 默认关闭，分片数据源按需连接 3307。这些专项能力及独立日志、链路、指标平台不参与默认启动。
- **示例日志**　`ruoyi-demo` 中的 `PropertiesMigrationListener` 会报告 `mqtt.client.biz-thread-pool-size` 和 `spring.ai.mcp.client.sse.connections.search.url` 已不受支持。两个客户端默认关闭，不影响应用启动。要使用这两个示例，先按相应组件版本更新配置。

停止时先在 IDEA 停止第 2 组，再停第 1 组。下列命令分别用于查看日志和停止中间件，`down` 会保留命名卷。加 `-v` 会删除本项目所有卷，包括数据库、配置及上传文件。

```powershell
docker compose -f script/docker/docker-compose.local.yml logs --tail 80 nacos-init mysql rmq-init
docker compose -f script/docker/docker-compose.local.yml down
```
