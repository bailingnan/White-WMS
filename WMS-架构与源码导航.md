# White-WMS 架构与源码导航

本地源码静态导读 · 后端 687d5955b · 前端 dfc9c62 · 端口和启用项以实际部署配置为准。未启动服务，未连接运行中的数据库或 Nacos。

## 目录

- [01　先读懂一次请求](#map)
- [02　工作区、构建与模块边界](#structure)
- [03　13 个可启动应用与网关路由](#services)
- [04　服务间调用与公共模块](#contracts)
- [05　从包结构看服务内部如何协作](#layers)
- [06　从业务动作追到真实调用点](#flows)
- [07　前端从启动到业务页面](#vue)
- [08　四套数据库、配置与部署](#ops)
- [09　按开发任务选择阅读起点](#reading)
- [10　HTTP 方法与权限索引](#endpoints)
- [11　逐目录职责与全部跟踪文件](#folders)

<a id="map"></a>

## 01　先读懂一次请求

White-WMS 当前是以 RuoYi-Cloud-Plus 6.1.0 为基础的微服务管理平台。前端是独立 Vue 单页应用，后端用 Maven 多模块组织源码，用 Spring Boot 进程划分运行边界。登录、权限、文件、通知、审批、任务调度和代码生成已有实现。

> **仓储业务的边界**　在当前两个仓库的模块、控制器、页面和建表脚本中，未发现独立的仓库、库位、SKU、库存台账、入出库单或盘点模块。下文仅在扩展示例中使用这些业务名。

```mermaid
flowchart TB
    U["Vue 3 + Axios"] --> P["Vite / Nginx"] --> G["Gateway MVC 8080"]
    N["Nacos 配置与服务发现"] -.-> G
    G --> A["Auth 9210"]
    G --> S["System 9201"]
    G --> R["Resource 9204"]
    A -. "Dubbo 查用户" .-> S
    S -. "Dubbo 发公告" .-> R
    S --> D["MySQL ry-cloud"]
    R --> D
    A --> C["Redis"]
    R --> C
    R --> O["S3 兼容存储"]
```

### 示例　打开用户管理列表

1. 页面 `src/views/system/user/index.vue` 调用 `api.listUser`。API 定义在 `src/api/system/user/index.ts`，请求参数包含分页、搜索条件和日期范围。
2. 开发请求为 `GET /dev-api/system/user/list`。`vite.config.ts` 删除 `/dev-api`，转给 `localhost:8080/system/user/list`。生产示例由 Nginx 删除 `/prod-api`。
3. 网关 `AuthFilter` 检查登录、客户端标识与访问规则。`ruoyi-gateway.yml` 选中 `lb://ruoyi-system`，通过 `StripPrefix=1` 去掉 `/system`，服务端实际匹配 `GET /user/list`。
4. `SysUserController.list` 要求 `system:user:list`，用 `SysUserBo` 绑定查询条件，`PageQuery` 绑定分页。`SysUserServiceImpl.selectPageUserList` 调用 `buildQueryWrapper` 构造用户、部门及下级部门等条件。
5. `SysUserMapper.selectPageUserList` 是 Java 默认方法，带 `@DataPermission` 和 `@DataColumn`。查询由 `selectVoPage` 完成，过滤列包括 `dept_id` 和 `create_by`。本例的 `SysUserMapper.xml` 只有命名空间。
6. 查询结果封装为 `R<PageResult<SysUserVo>>`。字段增强可处理部门名、头像 URL 和敏感信息。前端 `request.ts` 返回业务响应体，页面读取 `res.data.rows` 和 `res.data.total`。

> **建议断点**　依次停在 `AuthFilter`、`SysUserController.list`、`SysUserServiceImpl.selectPageUserList`、`SysUserMapper.selectPageUserList`。要追数据范围，再进 `PlusDataPermissionHandler.getSqlSegment`。

<a id="structure"></a>

## 02　工作区、构建与模块边界

| 位置 | 组成与用途 |
| --- | --- |
| `White-WMS/` | 后端 Git 仓库，分支 `6.X`，提交 `687d5955b`。1213 个跟踪文件，1046 个子目录。 |
| `White-WMS-Frontend/` | 前端 Git 仓库，分支 `6.X-Vue`，提交 `dfc9c62`。420 个跟踪文件，154 个子目录。 |
| `compose.white-wms.yaml` | 位于两个仓库旁边的本地开发编排文件，不属于两个 Git 仓库。按相对路径引用后端资源。 |

统计口径为两个工作树的 `git ls-files`。后端 879 份 Java 源文件中，807 份位于主源码，72 份位于测试源码。前端共 103 份 Vue 文件，56 份在 views，包含子页面与弹窗。目录计数不含仓库根和工作区根，索引额外列出两个仓库根。

### 58 个 Maven 工程怎样分组

| 项目 | 类型 | 作用 |
| --- | --- | --- |
| `ruoyi-cloud-plus` | 聚合 7 个子项 | Maven 根工程。统一 JDK、框架版本、插件、编译参数及 dev 和 prod 环境占位符，聚合 7 个一级项目。 |
| `ruoyi-auth` | 可启动 JAR | 处理验证码、登录、注册、退出和第三方绑定。通过 grantType 选择密码、短信、邮箱、社交或小程序策略，借助 Dubbo 取用户和客户端信息，再由 Sa-Token 建立会话。 |
| `ruoyi-gateway` | 可启动 JAR | Spring Cloud Gateway Server Web MVC 运行在 Servlet 栈，工程引入 Jetty。负责白名单、登录态、客户端访问规则、转发头、请求日志、CORS 与路由，GatewayHttpClientConfig 配置下游连接池。 |
| `ruoyi-visual` | 聚合 3 个子项 | 聚合监控、调度和 AI 管理端。三个子模块各自有 Spring Boot 入口。 |
| `ruoyi-modules` | 聚合 6 个子项 | 聚合系统、资源、代码生成、任务执行、工作流与 AI 接入 6 个服务，各自打包。 |
| `ruoyi-api` | 聚合 4 个子项 | 3 组 Dubbo 接口与传输对象，加 1 个版本清单。调用双方共享接口，服务实现保留在业务模块。 |
| `ruoyi-common` | 聚合 35 个子项 | 35 个子项目，含 2 个 BOM 和 33 个 JAR。通过依赖、自动配置、SPI 或资源文件提供能力。 |
| `ruoyi-example` | 聚合 2 个子项 | 两个可启动样例工程，分别演示框架集成和消息中间件。基础登录链路无需启动这两个服务。 |

58 = 1 个根 POM + 5 个分组 POM + 3 个 BOM + 36 个供引用的 JAR + 13 个可启动 JAR。根 POM 有 7 个一级项目，其中 auth 和 gateway 直接运行。业务、控制台和样例的入口分布在另外三个聚合目录。`script` 是部署资料目录。

| 位置或组件 | 版本与作用 |
| --- | --- |
| 根 `pom.xml` | 平台 6.1.0，JDK 25，Spring Boot 4.1.2，Spring Cloud 2025.1.4。默认 dev，另有 prod。Maven 在处理资源时替换 `@profiles.active@`、`@nacos.server@` 等标记。 |
| `ruoyi-common-alibaba-bom` | Spring Cloud Alibaba 2025.1.0.0，Dubbo 3.3.6，Nacos Client 3.3.0，Seata 2.6.0。实际注册、调用及事务状态由服务依赖与配置决定。 |
| 关系型数据 | MyBatis-Plus 3.5.18、MPJ 1.5.9、动态数据源 4.6.0 与 HikariCP。MapStruct Plus 在编译期参与对象转换。 |
| 登录与缓存 | Sa-Token 1.46.0、Redisson 4.8.0、Lock4j 2.2.7。Spring Cache 与本地缓存适配见 redis 模块。 |
| 流程、任务与 AI | Warm-Flow 2.1.1、LiteFlow 2.16.3.1、SnailJob 2.0.2、Snail AI 1.1.1、Spring AI 2.0.2。 |
| 前端 `package.json` | Vue 3.5.44、Vue Router 5.4.0、Pinia 4.1.0、Element Plus 2.14.7、Axios 1.20.0，Vite ^8.3.5、TypeScript ^6.0.3，pnpm 10.34.5。以上均为仓库声明。 |

### 为什么公共模块不需要单独启动

一个业务 POM 选择所需 JAR。部分公共 JAR 使用 `META-INF/spring/org.springframework.boot.autoconfigure.AutoConfiguration.imports` 暴露候选配置，配置类再按条件创建 Bean。另有 Dubbo SPI、纯依赖包和日志 XML。以推送为例，resource 引入 common-push 后才具备 SseController，message.transport 决定使用的通道。

在主资源目录共找到 28 份自动配置 imports 文件。DB、RPC 和控制台还有 10 个位于第三方包名下的 Java 文件，例如 MPJSqlInjector、SeataHandlerInterceptor、RedissonMetadataReport。升级依赖时需要对照这些同包适配实现。

<a id="services"></a>

## 03　13 个可启动应用与网关路由

| 应用 | HTTP | 启动类 | 使用的主库或连接方式 |
| --- | --- | --- | --- |
| `ruoyi-gateway` | 8080 | `RuoYiGatewayApplication` | Redis + 服务发现 |
| `ruoyi-snailjob-server` | 8800 | `SnailJobServerApplication` | ry-job |
| `ruoyi-snailai-server` | 8900 | `SnailAiServerApplication` | ry-ai |
| `ruoyi-monitor` | 9100 | `RuoYiMonitorApplication` | 应用发现和 Actuator |
| `ruoyi-system` | 9201 | `RuoYiSystemApplication` | ry-cloud |
| `ruoyi-gen` | 9202 | `RuoYiGenApplication` | ry-cloud（主源） |
| `ruoyi-job` | 9203 | `RuoYiJobApplication` | ry-job |
| `ruoyi-resource` | 9204 | `RuoYiResourceApplication` | ry-cloud |
| `ruoyi-workflow` | 9205 | `RuoYiWorkflowApplication` | ry-workflow |
| `ruoyi-ai` | 9206 | `RuoYiAiApplication` | Snail AI 服务 |
| `ruoyi-auth` | 9210 | `RuoYiAuthApplication` | Redis + 系统 RPC |
| `ruoyi-demo` | 9401 | `RuoYiDemoApplication` | ry-cloud，另有分片示例源 |
| `ruoyi-test-mq` | 9402 | `RuoYiTestMqApplication` | 三种 MQ 示例 |

端口来自各模块 `src/main/resources/application.yml` 的 `server.port`。这里列出代码入口及示例配置，实际部署可覆盖端口。Dubbo 使用单独协议，公共配置中协议端口为 -1，HTTP 端口不能直接当作 RPC 端口。

### 9 条显式网关路由

| 请求匹配 | 目标 | 到达服务前 | 示例 |
| --- | --- | --- | --- |
| `/auth/**` | `ruoyi-auth` | 去首段 | `/auth/login → /login` |
| `/tool/**` | `ruoyi-gen` | 去首段 | `/tool/gen/list → /gen/list` |
| `/system/**,/monitor/**` | `ruoyi-system` | 去首段 | `/monitor/online/list → /online/list` |
| `/resource/**` | `ruoyi-resource` | 去首段 | `/resource/oss/upload → /oss/upload` |
| `/snail-ai/**` | `ruoyi-ai` | 去首段 | `/snail-ai/user/register → /user/register` |
| `/workflow/**` | `ruoyi-workflow` | 去首段 | `/workflow/task/completeTask → /task/completeTask` |
| `/warm-flow-ui/**,/warm-flow/**` | `ruoyi-workflow` | 保留路径 | `/warm-flow-ui/index.html 原样转发` |
| `/demo/**` | `ruoyi-demo` | 去首段 | `/demo/demo/list → /demo/list` |
| `/test-mq/**` | `ruoyi-test-mq` | 去首段 | `/test-mq/kafka/send → /kafka/send` |

> **三个容易混淆的入口**　`/monitor/**` 路由到系统服务。Spring Boot Admin 控制台是独立的 9100 端口。`ruoyi-job` 是任务执行器，SnailJob 控制台在 8800。`/snail-ai/**` 经网关访问 9206 的应用接入层，8900 提供 AI 管理端。

### 每个进程负责什么

| 应用 | 职责 | 建议先读 |
| --- | --- | --- |
| `ruoyi-gateway` | Spring Cloud Gateway Server Web MVC 运行在 Servlet 栈，工程引入 Jetty。负责白名单、登录态、客户端访问规则、转发头、请求日志、CORS 与路由，GatewayHttpClientConfig 配置下游连接池。 | AuthFilter、ForwardAuthFilter、GatewayHttpClientConfig |
| `ruoyi-snailjob-server` | 引入 SnailJob Server starter，承载控制台、调度、重试、执行记录和工作流任务管理。Web 路径 /snail-job，服务端通信端口 17888。 | SnailJobServerApplication、SecurityConfig |
| `ruoyi-snailai-server` | 引入 Snail AI starter，负责管理、模型及智能体等平台能力。Web 路径 /snail-ai，gRPC 端口 18888，管理数据保存在 ry-ai。 | SnailAiServerApplication、ActuatorAuthFilter |
| `ruoyi-monitor` | Spring Boot Admin 服务端，从注册中心发现应用，提供监控界面、告警通知及 Prometheus 服务发现端点。 | RuoYiMonitorApplication、PrometheusController、CustomNotifier |
| `ruoyi-system` | 用户与组织、角色菜单、字典、配置、客户端、公告、第三方账号、个人中心、在线用户和审计日志。提供 12 个 Dubbo 实现。 | SysUserController、SysMenuServiceImpl、RemoteUserServiceImpl |
| `ruoyi-gen` | 读取数据库元数据，维护表及字段配置，按 FreeMarker 模板预览或打包 Java、Mapper XML、菜单 SQL 和 Vue 或 React 代码。 | GenController、GenTableServiceImpl、TemplateEngineUtils |
| `ruoyi-job` | 向 SnailJob 服务端接入任务执行能力。包含注解、类、广播、静态分片、Map、MapReduce 以及账单汇总示例。调度管理界面由另一个进程提供。 | TestAnnoJobExecutor、WechatBillTask、SummaryBillTask |
| `ruoyi-resource` | 维护文件元数据和存储配置，提供邮件、短信、消息盒子和消息推送。文件内容交给对象存储，消息通过本模块装配的推送组件下发。 | SysOssServiceImpl、RemoteMessageServiceImpl、SysMessageServiceImpl |
| `ruoyi-workflow` | Warm-Flow 管理流程定义、实例、任务和事件等待。LiteFlow 编排启动、办理、任务操作和实例删除步骤。含请假示例及跨服务接口。 | FlwTaskServiceImpl、WorkflowGlobalListener、RemoteWorkflowServiceImpl |
| `ruoyi-ai` | 引入 Snail AI 聊天、执行器和 OpenAPI starter。显式控制器通过当前用户的 ID 和昵称注册外部身份，前端取得 openId 后加载聊天页。 | SnailAiController、SnailAiConfig |
| `ruoyi-auth` | 处理验证码、登录、注册、退出和第三方绑定。通过 grantType 选择密码、短信、邮箱、社交或小程序策略，借助 Dubbo 取用户和客户端信息，再由 Sa-Token 建立会话。 | TokenController、IAuthStrategy、PasswordAuthStrategy |
| `ruoyi-demo` | 演示单表、树表、导入导出、Redis、加密、脱敏、分片、ES、MQTT 和 MCP 等能力。包含独立配置及测试，外部依赖按所用示例准备。 | TestDemoController、TestTreeController、McpDemoServerTool |
| `ruoyi-test-mq` | 对照 RabbitMQ、RocketMQ 和 Kafka 的发送与消费，含 RabbitMQ 延时和回调、RocketMQ 事务消息等代码。 | PushMessageController、RabbitCallback、TranscationRocketListener |

### 本地配置如何合并

服务从自身的 application.yml 获取应用名、环境和配置中心位置，再导入 Nacos 的 Data ID。通常位于 `public / DEFAULT_GROUP`。下表按声明顺序列出，是否已有远程配置依具体环境而定。

| 应用 | 导入的 Nacos 配置，按源码顺序 |
| --- | --- |
| `ruoyi-gateway` | `application-common.yml` → `ruoyi-gateway.yml` |
| `ruoyi-snailjob-server` | `datasource.yml` → `ruoyi-snailjob-server.yml` |
| `ruoyi-snailai-server` | `datasource.yml` → `ruoyi-snailai-server.yml` |
| `ruoyi-monitor` | `application-common.yml` → `ruoyi-monitor.yml` |
| `ruoyi-system` | `application-common.yml` → `datasource.yml` → `ruoyi-system.yml` |
| `ruoyi-gen` | `application-common.yml` → `datasource.yml` → `ruoyi-gen.yml` |
| `ruoyi-job` | `application-common.yml` → `datasource.yml` → `ruoyi-job.yml` |
| `ruoyi-resource` | `application-common.yml` → `datasource.yml` → `ruoyi-resource.yml` |
| `ruoyi-workflow` | `application-common.yml` → `datasource.yml` → `ruoyi-workflow.yml` |
| `ruoyi-ai` | `application-common.yml` → `ruoyi-ai.yml` |
| `ruoyi-auth` | `application-common.yml` → `ruoyi-auth.yml` |
| `ruoyi-demo` | `application-common.yml` → `ruoyi-resource.yml` → `datasource.yml` |
| `ruoyi-test-mq` | `application-common.yml` |

两个控制台服务 snailjob-server、snailai-server 各自导入数据源和专用配置。demo 复用 ruoyi-resource.yml，另有到 3307 端口的分片示例数据源。test-mq 的消息连接参数主要在自己的 application.yml。

<a id="contracts"></a>

## 04　服务间调用与公共模块

前端 `src/api` 是浏览器侧 HTTP 调用封装。后端 `ruoyi-api` 是服务间共享的 Java 接口。`ruoyi-auth` 调用 `RemoteUserService` 时，服务发现提供目标地址，Dubbo 直接调用系统服务的实现，不经过前端所用的 HTTP 网关。

| 契约模块 | 用途 | 入口 |
| --- | --- | --- |
| `ruoyi-api-bom` | 在 dependencyManagement 中统一三组接口工件的版本，无业务实现。 | pom.xml |
| `ruoyi-api-resource` | 声明文件查询、消息推送、邮件和短信能力。RemoteFileServiceMock 提供降级值，RemoteMessageServiceStub 对远程推送异常记日志。 | RemoteMessageService、RemotePushPayLoad |
| `ruoyi-api-system` | 声明用户、客户端、权限、角色、岗位、部门、字典、配置、日志、数据范围、社交和审批人查询等契约，共享 LoginUser 与传输对象。 | RemoteUserService、LoginUser |
| `ruoyi-api-workflow` | 声明流程启动、办理、状态、变量和事件操作，提供 Mock、远程 DTO 与流程事件定义。 | RemoteWorkflowService、ProcessEvent |

### 17 个服务契约如何找到实现与调用方

公共配置将 Dubbo 注册中心指向 Nacos 的 `DUBBO_GROUP`，元数据上报到 Redis。`common-dubbo.yml` 声明消费者 `check: false`、`retries: 0`，公共配置声明默认超时 3000 毫秒。启动时不强制检查提供者意味着部分问题可能在第一次 RPC 时暴露。

| 接口与用途 | 提供者 | 代码中的直接引用类 |
| --- | --- | --- |
| `RemoteFileService`　按文件标识取 URL 或文件信息。 | `ruoyi-resource` · `RemoteFileServiceImpl` | OssUrlTranslationImpl |
| `RemoteMailService`　发送邮件。 | `ruoyi-resource` · `RemoteMailServiceImpl` | FlwCommonServiceImpl |
| `RemoteMessageService`　向指定用户或全部用户发布消息与结构化载荷。 | `ruoyi-resource` · `RemoteMessageServiceImpl` | TokenController、SysNoticeController、FlwCommonServiceImpl |
| `RemoteSmsService`　发送短信。 | `ruoyi-resource` · `RemoteSmsServiceImpl` | FlwCommonServiceImpl |
| `RemoteClientService`　按客户端标识获取可用授权方式和访问限制。 | `ruoyi-system` · `RemoteClientServiceImpl` | TokenController、LogEventListener |
| `RemoteConfigService`　读注册开关和配置值，支持转为不同类型。 | `ruoyi-system` · `RemoteConfigServiceImpl` | TokenController |
| `RemoteDataScopeService`　查询角色自定义部门与部门子树范围。 | `ruoyi-system` · `RemoteDataScopeServiceImpl` | SysDataScopeService |
| `RemoteDeptService`　获取部门及名称，供翻译与流程使用。 | `ruoyi-system` · `RemoteDeptServiceImpl` | DeptNameTranslationImpl、FlwChartExtServiceImpl、FlwTaskAssigneeServiceImpl |
| `RemoteDictService`　给业务模块提供字典类型、条目和标签。 | `ruoyi-system` · `RemoteDictServiceImpl` | DictServiceImpl、FlwNodeExtServiceImpl |
| `RemoteLogService`　保存登录信息与操作日志。 | `ruoyi-system` · `RemoteLogServiceImpl` | LogEventListener |
| `RemotePermissionService`　按用户查询菜单权限和角色权限。 | `ruoyi-system` · `RemotePermissionServiceImpl` | PermissionServiceImpl |
| `RemotePostService`　批量解析岗位名称。 | `ruoyi-system` · `RemotePostServiceImpl` | FlwTaskAssigneeServiceImpl |
| `RemoteRoleService`　批量解析角色名称。 | `ruoyi-system` · `RemoteRoleServiceImpl` | FlwTaskAssigneeServiceImpl |
| `RemoteSocialService`　查询和维护外部账号绑定。 | `ruoyi-system` · `RemoteSocialServiceImpl` | TokenController、SysLoginService、SocialAuthStrategy |
| `RemoteTaskAssigneeService`　按角色、岗位、部门、用户筛选办理人。 | `ruoyi-system` · `RemoteTaskAssigneeServiceImpl` | FlwTaskAssigneeServiceImpl |
| `RemoteUserService`　按用户名、邮箱、手机号等获取登录资料和用户信息。 | `ruoyi-system` · `RemoteUserServiceImpl` | UserLoginSuccessListener、SysLoginService、EmailAuthStrategy、PasswordAuthStrategy、SmsAuthStrategy、SocialAuthStrategy、XcxAuthStrategy、NicknameTranslationImpl、UserNameTranslationImpl、WorkflowSideEffectListener、TaskOpNotifyComponent、FlwChartExtServiceImpl、FlwTaskAssigneeServiceImpl、FlwTaskServiceImpl |
| `RemoteWorkflowService`　远程启动、完成、删除、查状态和变量，操作流程事件。 | `ruoyi-workflow` · `RemoteWorkflowServiceImpl` | 本仓库主源码未匹配到直接 @DubboReference 字段。请假示例走本地 WorkflowService。 |

表中按主源码的 `@DubboReference` 字段归类，公共库中的调用点可能被多个应用装配。接口存在与某业务真实发起 RPC 是两个判断。`RemoteMessageServiceStub` 的异常处理只对选择该 Stub 的引用起作用，例如登录欢迎消息。

### 35 个公共子模块

表中“直接引用”仅统计其他工程 POM 中直接声明该工件的普通依赖，去掉注释、版本清单和测试依赖。传递依赖、运行期装配以及根 POM 对 BOM 的导入单独理解。

### 基础、Web 与数据访问

| 子模块 | 主要职责 | 关键类或资源 | 直接引用 |
| --- | --- | --- | --- |
| `ruoyi-common-core` | 统一返回 R、分页 PageResult、异常、常量、校验分组、线程池、对象转换、树结构和基础服务接口。 | R、PageResult、MapstructUtils | 16 |
| `ruoyi-common-web` | MVC 控制器基类、异常处理、资源与国际化配置、XSS 过滤及响应增强，提供共用日志配置和 IP 库。 | BaseController、GlobalExceptionHandler、ResponseEnhancementAdvice | 9 |
| `ruoyi-common-json` | 配置 Jackson，处理大数、时间和 JSON 校验。增强组件在返回前收集字段、准备数据、处理值。 | JacksonConfig、JsonValueEnhancer、JsonFieldProcessor | 11 |
| `ruoyi-common-mybatis` | 扩展 MyBatis-Plus 和 MPJ，提供主键、公共字段、分页、链式查询、联表、数据权限、SQL 日志与动态数据源端点。 | BaseMapperPlus、QueryBuilder、PlusDataPermissionInterceptor | 6 |
| `ruoyi-common-redis` | Redisson、Spring Cache 与 Caffeine 装饰器，另含分布式锁、限流、重复提交校验、序列号和发布订阅工具。 | RedisUtils、PlusSpringCacheManager、RepeatSubmitAspect | 15 |
| `ruoyi-common-excel` | 基于 Fesod 处理读取、写出、监听器、字典与枚举转换、合并单元格、必填标记和下拉选项。 | ExcelBuilder、ExcelWriterWrapper | 3 |
| `ruoyi-common-doc` | 对接 SpringDoc，读取 JavaDoc 与 Sa-Token 注解元数据，定制接口标签和操作说明。 | SpringDocAutoConfiguration、JavadocOperationCustomizer | 8 |

### 认证、权限与响应处理

| 子模块 | 主要职责 | 关键类或资源 | 直接引用 |
| --- | --- | --- | --- |
| `ruoyi-common-satoken` | 封装登录上下文和 Token Session。PlusSaTokenDao 对接 Redis 与短时本地缓存，SaPermissionImpl 提取权限和角色。 | LoginHelper、PlusSaTokenDao、SaPermissionImpl | 6 |
| `ruoyi-common-security` | 注册 SaInterceptor 处理权限注解。按配置校验网关 Same-Token，单独处理 Actuator 认证。 | SecurityConfiguration | 9 |
| `ruoyi-common-encrypt` | 区分接口请求响应加解密与 MyBatis 字段处理，分别由注解、配置、过滤器和拦截器参与。 | ApiEncrypt、CryptoFilter、EncryptField | 3 |
| `ruoyi-common-sensitive` | 按字段策略和权限决定邮箱、手机等值的显示形式，接入 JSON 增强。 | Sensitive、SensitiveJsonFieldProcessor | 2 |
| `ruoyi-common-translation` | 把用户、部门、字典、文件标识等转换为显示值或 URL，支持批量准备数据。 | Translation、TranslationInterface、TranslationJsonFieldProcessor | 4 |
| `ruoyi-common-service-impl` | 实现 core 中的字典与权限接口，内部使用系统 Dubbo 契约，让其他模块通过统一接口获取数据。 | DictServiceImpl、PermissionServiceImpl | 5 |
| `ruoyi-common-social` | 封装 JustAuth 的平台配置、授权请求与 Redis 状态缓存，auth 负责登录流程。 | SocialUtils、AuthRedisStateCache | 1 |

### 配置、RPC、事务与事件

| 子模块 | 主要职责 | 关键类或资源 | 直接引用 |
| --- | --- | --- | --- |
| `ruoyi-common-nacos` | 仅用 POM 引入服务发现和配置客户端，服务名、命名空间与 Data ID 在应用配置里设置。 | pom.xml | 13 |
| `ruoyi-common-dubbo` | 提供请求过滤、异常处理、注册中心及元数据配置。通过 Dubbo SPI 接入基于 Redisson 的元数据上报。 | DubboRequestFilter、RedissonMetadataReport、common-dubbo.yml | 10 |
| `ruoyi-common-loadbalancer` | 提供 Spring Cloud 与 Dubbo 的本机优先、随机回退策略。实际采用哪种策略取决于依赖与装配。 | CustomSpringCloudLoadBalancer、CustomDubboLoadBalancer | 0 |
| `ruoyi-common-seata` | 引入 Seata starter 与 Dubbo 过滤器，提供 HTTP XID 透传适配。当前公共配置禁用 Seata。 | SeataHandlerInterceptor、SeataRestTemplateInterceptor | 4 |
| `ruoyi-common-bus` | 在没有其他 Stream Binder 等条件满足时，配置基于 Redis Stream 的 Spring Cloud Bus 绑定器，包含消费组、确认、重试与死信处理。 | RedisMessageChannelBinder、NoExternalStreamBinderCondition | 2 |

### 通知、文件、调度与扩展

| 子模块 | 主要职责 | 关键类或资源 | 直接引用 |
| --- | --- | --- | --- |
| `ruoyi-common-oss` | 封装 S3 兼容客户端、桶访问策略、上传下载、异步任务和实例工厂。元数据业务属于 resource。 | OssFactory、OssClient、DefaultOssClientImpl | 1 |
| `ruoyi-common-mail` | 装配邮件参数和构造器，封装收件人、正文与附件发送能力。仓库资源配置默认关闭邮件。 | MailConfiguration、MailBuilder | 2 |
| `ruoyi-common-sms` | 集成 SMS4J，提供短信存储适配和异常处理，供应商参数在资源服务配置中。 | SmsAutoConfiguration、PlusSmsDao | 2 |
| `ruoyi-common-push` | 按配置装配 SSE 或 WebSocket，按用户管理本机连接，使用 Redis 主题让多个资源服务实例分发消息。 | PushHelper、MessageTopicListener、SseEmitterSessionManager | 1 |
| `ruoyi-common-job` | 为任务执行器装配 SnailJob 客户端与服务端连接参数。 | SnailJobConfig、SnailJobServerProperties | 1 |
| `ruoyi-common-liteflow` | 包装 LiteFlow 执行、条件、上下文校验和失败处理。流程业务链定义放在 workflow 的资源目录。 | LiteFlowUtils、LiteFlowAutoConfiguration | 1 |
| `ruoyi-common-ai` | 封装 Snail AI 聊天、执行器与 OpenAPI starter 的启用条件。 | SnailAiConfig | 1 |
| `ruoyi-common-mcp` | 引入 Spring AI MCP Web MVC 服务端和客户端，提供工具调用、资源读取和结果封装。 | McpClientTemplate、McpAutoConfiguration | 1 |
| `ruoyi-common-mqtt` | 基于 mica-mqtt 封装客户端、连接与全局消息监听，demo 中有使用入口。 | MqttAutoConfiguration、MqttClientGlobalMessageListener | 1 |
| `ruoyi-common-elasticsearch` | 引入 Easy-ES 自动配置和环境处理器。文档模型、Mapper 及操作示例在 demo 中。 | EasyEsConfiguration、ActuatorEnvironmentPostProcessor | 1 |

### 审计、监控与版本管理

| 子模块 | 主要职责 | 关键类或资源 | 直接引用 |
| --- | --- | --- | --- |
| `ruoyi-common-log` | 用注解、切面、事件与远程日志服务记录业务操作和登录事件。 | Log、LogAspect、LogEventListener | 7 |
| `ruoyi-common-logstash` | 提供 Logback 的 Logstash 输出配置与编码器依赖，属于资源型模块。 | logback-logstash.xml | 0 |
| `ruoyi-common-skylog` | 提供 SkyWalking trace 工具包和日志格式片段，调用追踪还需相应运行环境。 | logback-skylog.xml | 0 |
| `ruoyi-common-prometheus` | 引入 Actuator 和 Micrometer Prometheus registry，供指标采集使用。 | PrometheusConfiguration | 0 |
| `ruoyi-common-bom` | 以 dependencyManagement 统一公共模块及相关工件版本。版本管理本身不会将每个依赖装入服务。 | pom.xml | 根 POM 导入 |
| `ruoyi-common-alibaba-bom` | 管理 Spring Cloud Alibaba、Nacos Client、Dubbo、Seata 及扩展版本，供根 POM 导入。 | pom.xml | 根 POM 导入 |

### 13 个应用具体引入哪些内部库

这里省略公共依赖的 `ruoyi-common-` 前缀。只列当前应用自身 POM 的直接依赖。举例来说，auth 可经 service-impl 等公共库的传递依赖拿到 api-system。

| 应用 | 公共库后缀 | 直接声明的契约 JAR |
| --- | --- | --- |
| `ruoyi-gateway` | nacos、satoken、json、redis | 无 |
| `ruoyi-snailjob-server` | nacos | 无 |
| `ruoyi-snailai-server` | nacos | 无 |
| `ruoyi-monitor` | nacos | 无 |
| `ruoyi-system` | nacos、log、service-impl、doc、web、mybatis、dubbo、seata、redis、security、translation、sensitive、encrypt、excel | ruoyi-api-system、ruoyi-api-resource、ruoyi-api-workflow |
| `ruoyi-gen` | nacos、log、redis、doc、web、mybatis、dubbo、security | 无 |
| `ruoyi-job` | nacos、log、web、dubbo、mybatis、job、security | ruoyi-api-system |
| `ruoyi-resource` | nacos、doc、dubbo、seata、web、log、redis、oss、mail、sms、mybatis、security、translation、push、service-impl | ruoyi-api-system、ruoyi-api-resource |
| `ruoyi-workflow` | nacos、doc、mybatis、web、log、redis、excel、translation、security、liteflow、dubbo、seata、service-impl、bus | ruoyi-api-workflow |
| `ruoyi-ai` | nacos、ai、doc、satoken、dubbo、web、security | ruoyi-api-system |
| `ruoyi-auth` | nacos、security、social、log、doc、web、redis、encrypt、dubbo、seata、service-impl | ruoyi-api-resource |
| `ruoyi-demo` | nacos、log、doc、security、web、mybatis、dubbo、redis、mail、sms、encrypt、elasticsearch、translation、sensitive、mqtt、mcp、excel | 无 |
| `ruoyi-test-mq` | nacos、security、doc、web | 无 |

<a id="layers"></a>

## 05　从包结构看服务内部如何协作

以 `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system` 为例。一个业务服务通常以包名划分职责，同一个应用可以同时接收 HTTP 和 Dubbo 请求。Controller 暴露 HTTP，dubbo 包实现远程接口，两者可以调用相同的业务逻辑。

| 目录或文件 | 边界与原因 | 用户管理例子 |
| --- | --- | --- |
| `src/main/java` | Maven 生产 Java 源码，org/dromara 主要承载包名。 | `RuoYiSystemApplication` 引导 Spring Boot。 |
| `controller/system` | 绑定参数、权限声明、输入校验、审计和返回封装。 | `SysUserController.list` 接受查询对象和分页参数。 |
| `domain` | 实体对应数据列，关系表可有独立实体。 | `SysUser`、`SysUserRole`、`SysUserPost`。 |
| `domain/bo` | 接收查询、创建或修改请求，包含校验与辅助条件。 | `SysUserBo` 还有查询用的 ID 集合等字段。 |
| `domain/vo` | 面向调用端的输出模型，允许附加展示字段和翻译规则。 | `SysUserVo`、`SysUserImportVo`、`SysUserExportVo`。 |
| `domain/convert` | 定义专用转换，常规转换也可经 MapstructUtils 完成。 | `SysUserBoConvert`、`SysUserVoConvert`。 |
| `service` 与 `service/impl` | 定义本地业务接口、权限范围判断、编排和事务。 | `ISysUserService` → `SysUserServiceImpl`。 |
| `mapper` | Java 数据访问接口、默认方法与 Wrapper 条件，数据权限可在此声明。 | `SysUserMapper` 同时使用 `BaseMapperPlus` 和 `MPJBaseMapper`。 |
| `resources/mapper` | 自定义 SQL 的可选位置。当前 34 份 Mapper XML 中有显式 CRUD 标签的是 TestDemoMapper.xml 和 GenTableMapper.xml。 | `SysUserMapper.xml` 只有映射命名空间。 |
| `dubbo` | 向外部服务发布 API 契约的提供者实现。 | `RemoteUserServiceImpl.getUserInfo` 读取账户并构造 LoginUser。 |
| `event`、`listener` | 定义领域变化通知和消费行为。监听器还可负责导入、导出及转换。 | `OnlineUserCleanEvent`、`OnlineUserCleanListener`、`SysUserImportListener`。 |
| `src/main/resources` | 服务名、端口、Nacos 导入、日志、启动横幅等。 | `application.yml`、`logback-plus.xml`。 |
| `src/test/java` | 单元或集成测试，按模块实际存在情况组织。 | 例如 common-mybatis 中的 `MybatisPlusH2IntegrationTest`。 |

### 写入示例　新增一个用户

1. `POST /system/user` 路由到 `SysUserController.add`。`@SaCheckPermission` 检查 `system:user:add`，`@RepeatSubmit` 控制重复提交，`@Log` 记录新增操作。
2. Controller 按调用者权限检查部门范围、用户名及可选的手机和邮箱唯一性，处理登录密码，调用 `userService.insertUser`。
3. `SysUserServiceImpl.insertUser` 通过 `@Transactional(rollbackFor = Exception.class)` 把主表写入、岗位关联和角色关联纳入同一个本地事务，对应 `sys_user`、`sys_user_post`、`sys_user_role`。
4. 审计另走 `LogAspect`、`OperLogEvent` 和 `LogEventListener`，通过 `RemoteLogService` 写入操作日志。不能由审计切面推断另一远程服务也在同一事务中。

### 权限问题应在哪一层排查

| 现象 | 优先查看 | 核对内容 |
| --- | --- | --- |
| 看不到菜单 | `sys_menu`、`sys_role_menu`、`SysMenuServiceImpl`、`store/modules/permission.ts` | 是否已授权，组件路径是否对应 views，路由名是否冲突。 |
| 页面有，按钮没有 | `v-hasPermi`、`src/directive/permission`、用户权限集合 | 按钮权限字符串与用户实际持有值是否一致。 |
| 网关拒绝请求 | `AuthFilter`、`ForwardAuthFilter`、`SecurityConfiguration` | 令牌、clientid、客户端可访问路径、IP 规则和 Same-Token 是否匹配。 |
| 接口拒绝操作 | `@SaCheckPermission`、`SaPermissionImpl` | 方法权限、当前会话和授权集合。隐藏按钮只控制交互。 |
| 接口成功但少数据 | `DataPermissionAdvice`、`PlusDataPermissionInterceptor`、`PlusDataPermissionHandler` | 核对角色数据范围与表别名。支持全部、自定义部门、本部门、本部门及以下、本人、本部门及以下或本人。 |

<a id="flows"></a>

## 06　从业务动作追到真实调用点

### 登录、用户信息与动态菜单

1. `src/views/login.vue` 与 `src/api/login.ts` 使用 `/auth/code` 获取验证码，登录提交 `/auth/login`。请求默认携带 clientId 和 password 授权类型，公共请求封装负责可选加密。
2. `TokenController.login` 通过 `RemoteClientService.queryByClientId` 校验客户端状态和授权类型。`IAuthStrategy` 选择对应的 Spring Bean，例如 `PasswordAuthStrategy`。
3. 密码策略在开启验证码时读取并删除 Redis 中的验证码，调用 `RemoteUserService.getUserInfo` 加载登录资料。系统服务检查用户状态，`SysLoginService` 结合 Redis 处理连续失败次数。
4. `LoginHelper.login` 调用 Sa-Token 登录并把 LoginUser 放入 Token Session，返回访问令牌、有效期与客户端标识。`TokenController` 还安排了 5 秒后的欢迎消息。
5. `src/permission.ts` 在有令牌且角色信息尚未加载时请求 `/system/user/getInfo`，再由权限 Store 请求 `/system/menu/getRouters`。`SysMenuController` 按用户查询菜单树，`SysMenuServiceImpl.buildMenus` 生成 RouterVo。
6. `store/modules/permission.ts` 预收集 `views/**/*.vue`，对 Layout、ParentView 和 InnerLink 特殊处理，用组件标识找到 Vue 文件，再由 `router.addRoute` 动态注册。

### 发布公告与多实例实时推送

1. `SysNoticeController.add` 先新增 `sys_notice`，再调用 `RemoteMessageService.publishAllPayload`。公告原文和个人消息盒子在不同业务表里。
2. `RemoteMessageServiceImpl` 调用 `SysMessageServiceImpl.storeAll` 或 `storeUsers`。符合 MESSAGE 或 NOTICE 规则并排除 LLM 来源的载荷才会写入 `sys_message`，写入后补充 messageId。
3. `PushHelper.publishAll` 或 `publishMessage` 交给会话管理器发布 Redis 主题 `global:message`。各实例的 `MessageTopicListener` 接收后只向本机持有的连接发送。SSE 按用户与令牌保存 emitter，超时、错误或完成时清理。
4. `src/layout/index.vue` 挂载后先经 `initMessageBox` 请求 `/resource/message/box`，再调用 `initPush`。开发环境使用 `/resource/message` 建立 SSE，服务内部路径为 `/message`。退出逻辑调用 `closePush`，SSE 还请求关闭端点。
5. 资源配置默认 `transport: sse`，心跳 60 秒、连接时限 86400000 毫秒。WebSocket 有独立实现，切换时要一并检查前端配置和代理。消息盒子按系统、公告、工作流分类，查询近 30 天每类最多 100 条，已读标识由前端按用户本地保存。

> **推送主题与事件总线的区别**　用户通知使用 Redis 发布订阅与本地连接。common-bus 在满足条件时用 Redis Stream 连接 Spring Cloud Bus。独立 test-mq 服务再演示 RabbitMQ、Kafka 和 RocketMQ。三者的入口和消息语义不同，实时订阅本身没有断线历史回放保证。

### 文件上传与 URL 展示

1. `POST /resource/oss/upload` 到 `SysOssController`。`SysOssServiceImpl.upload` 用 `OssFactory.instance` 取得配置对应的客户端，生成对象键并上传文件内容。
2. 上传成功后由 `buildResultEntity` 构造元数据，`ossMapper.insert` 写入 `sys_oss`。配置在 `sys_oss_config`，启动时 `ResourceApplicationRunner` 负责初始化。
3. `OssConfigChangeListener` 在配置事务提交后同步缓存并移除旧客户端。用户头像等字段可经 `OssUrlTranslationImpl` 调用 `RemoteFileService` 解析 URL。排障时分别查文件对象、元数据和显示值。

### 请假审批、流程状态与消息通知

1. `workflow/leave` 页面通过 `POST /workflow/leave/submitAndFlowStart` 进入 `TestLeaveController`。`TestLeaveServiceImpl` 保存请假业务，携带 businessId、flowCode 和变量，默认流程编码为 `leave1`。
2. 同模块的 `WorkflowServiceImpl.startCompleteTask` 调用 `FlwTaskServiceImpl.startWorkFlow`，获得任务 ID 后再调用 `completeTask`。远程接入则有 `RemoteWorkflowServiceImpl` 可用。
3. LiteFlow 在 `resources/liteflow/task-chain.el.xml` 定义启动、办理、任务操作三条链。启动链区分已有实例续交和新实例启动。`instance-chain.el.xml` 定义删除链。Warm-Flow 负责实际流程定义、节点流转和任务状态。
4. `WorkflowGlobalListener` 通过 `FlowProcessEventHandler` 发布业务状态和任务事件。`TestLeaveServiceImpl.processHandler` 根据业务 ID 更新请假状态。`WorkflowSideEffectListener` 处理抄送与通知，`FlwCommonServiceImpl` 按类型调用资源服务。
5. 设计器页面 `processDefinition/design.vue` 内嵌 `/warm-flow-ui/index.html`。这一组路由在网关保留原路径。

### 代码生成如何贯通前后端

1. `views/tool/gen` 调用 `/tool/gen/db/list` 等接口。`GenController` 与 `GenTableServiceImpl` 读取数据源元数据并把生成选项写入 `gen_table` 和 `gen_table_column`。
2. `TemplateEngineUtils` 根据表类型、数据源与前端类型选择模板，并生成渲染上下文。`PathNamedTemplate` 用于记录模板路径与渲染。
3. 预览与下载由后端 `ruoyi-gen/src/main/resources/fm` 控制。Java、Vue、React、SQL、XML 的模板分别放在对应子目录。前端仓库根 `gen/` 为独立模板文件，不能假设修改它会改变服务端生成结果。

### 调度和 AI 的两组服务

| 场景 | 应用侧 | 管理侧与数据 |
| --- | --- | --- |
| SnailJob | `ruoyi-job` 在 `snailjob/` 中实现各类执行器，配置组为 `ruoyi_group`，连接服务端 17888。 | `ruoyi-snailjob-server` 提供 8800 控制台，使用 `ry-job`。`sj_workflow` 表示调度任务编排，审批定义另在 `flow_definition`。 |
| Snail AI | `ruoyi-ai` 集成聊天、执行器和 OpenAPI。`SnailAiController` 在满足配置条件时注册当前登录用户，前端 `ai/chat` 取得 openId 后用 iframe 加载聊天。 | `ruoyi-snailai-server` 的管理端 8900、gRPC 18888，使用 `ry-ai`，包含模型、智能体、会话、知识库、MCP 和技能数据表。页面能否使用还取决于远程配置与路由。 |

<a id="vue"></a>

## 07　前端从启动到业务页面

`index.html` 加载 `src/main.ts`。入口安装 Router、Pinia、i18n、VxeUI、VxeTable 和插件，注册指令，挂载 `App.vue`。`src/router/index.ts` 使用 History 模式，本地维护登录、注册、重定向、首页、错误页和个人中心，业务菜单主要在登录后动态装入。

| 目录 | 主要用途 |
| --- | --- |
| `gen` | 前端独立保存的 FreeMarker 模板副本，便于参照 API、类型、标准列表和树表写法。后端运行时读取其自身 fm/vue。 |
| `public` | 直接作为站点资源提供的 favicon 与旧浏览器提示页。 |
| `src` | 应用源码。main.ts 挂载 App.vue，permission.ts 注册导航守卫，settings.ts 管理默认设置，animate.ts 定义动画相关选项。 |
| `src/api` | 封装请求及类型。login.ts 覆盖认证与用户信息，menu.ts 取动态菜单，types.ts 提供公共请求响应类型。 |
| `src/assets` | 参与 Vite 打包的样式、图片、图标等资源。 |
| `src/components` | 多个页面共用的 Vue 组件，按组件目录隔离。 |
| `src/directive` | 注册自定义 Vue 指令。 |
| `src/enums` | 语言、菜单、导航、响应码和侧栏主题枚举。 |
| `src/hooks` | 组合式函数，将表格、弹窗、加载和搜索等交互从页面中抽取。 |
| `src/lang` | Vue I18n 初始化和中英文词条。 |
| `src/layout` | 登录后的应用框架，组合导航与主视图，并初始化消息盒子和实时连接。 |
| `src/plugins` | 权限判断、缓存、下载、弹窗、标签页和 SVG 等插件入口。 |
| `src/router` | Vue Router 的 History 路由、登录和错误页面、个人中心等本地入口。 |
| `src/store` | 创建 Pinia 并导出全局状态容器。 |
| `src/types` | Axios、Vue 模块、Element Plus、路由、环境变量与全局 TypeScript 类型扩展。 |
| `src/utils` | request.ts 统一请求，auth.ts 维护令牌，push.ts 管推送，push-message.ts 与 message-read.ts 处理展示与已读。另含字典、权限、加密、校验、主题和文件工具。 |
| `src/views` | 按业务划分的页面，根下有首页、登录和注册页。动态菜单的组件标识与此目录相对路径匹配。 |
| `vite` | Vite 配套构建插件，vite.config.ts 位于仓库根。 |
| `vite/plugins` | 组合自动导入、组件注册、SVG 精灵、压缩、过渡检查、组件名扩展与 UnoCSS。 |

### 一张业务页面通常关联哪些文件

以用户管理为例，`views/system/user/index.vue` 保存交互状态和组件模板，`api/system/user/index.ts` 导出请求函数，`types.ts` 定义查询、表单及展示类型。`utils/request.ts` 配置 baseURL、clientid、Authorization、重复请求处理、可选加解密和响应码处理。公共交互从 hooks、components、plugins 和 directive 中取得。

| Pinia 文件 | 作用 |
| --- | --- |
| `src/store/modules/app.ts` | 管理布局、设备状态与侧边栏。 |
| `src/store/modules/user.ts` | 登录、用户基本信息、角色与权限列表、退出。 |
| `src/store/modules/permission.ts` | 取得菜单并映射为侧栏、顶部和动态路由。 |
| `src/store/modules/dict.ts` | 保存字典条目，减少重复加载。 |
| `src/store/modules/notice.ts` | 维护界面中的通知数据。 |
| `src/store/modules/settings.ts` | 管理主题、标题和布局偏好。 |
| `src/store/modules/tagsView.ts` | 维护访问历史、缓存视图与内嵌页面。 |

### 29 组业务页面与 API 的对应关系

下表页面列相对 `src/views/`，接口列相对 `src/api/`，以 @ 开始的布局路径相对 src。路径列省略本地或生产代理前缀。页面还可能请求字典、用户、部门等辅助数据。

| 页面 | API 目录 | 主要操作与网关路径 | 实现入口 |
| --- | --- | --- | --- |
| `system/user` | `system/user` | 用户管理、详情、分配角色、导入导出 · `/system/user` | SysUserController、SysProfileController |
| `system/user/profile` | `system/social` | 第三方授权、解绑和绑定列表 · `/auth/binding、/auth/unlock、/system/social` | TokenController、SysSocialController |
| `system/role` | `system/role` | 角色、菜单与部门权限、授权用户 · `/system/role` | SysRoleController |
| `system/dept` | `system/dept` | 部门树和组织结构维护 · `/system/dept` | SysDeptController |
| `system/post` | `system/post` | 岗位信息与按部门筛选 · `/system/post` | SysPostController |
| `system/menu` | `system/menu` | 菜单树、页面组件和按钮权限 · `/system/menu` | SysMenuController |
| `system/dict` | `system/dict/type` | 字典类型管理及刷新缓存 · `/system/dict/type` | SysDictTypeController |
| `system/dict` | `system/dict/data` | 字典条目、标签和值 · `/system/dict/data` | SysDictDataController |
| `system/client` | `system/client` | 客户端、授权方式及访问条件 · `/system/client` | SysClientController |
| `system/config` | `system/config` | 系统参数维护和按键名查询 · `/system/config` | SysConfigController |
| `system/notice` | `system/notice` | 公告编辑和发布 · `/system/notice` | SysNoticeController |
| `system/oss` | `system/oss` | 对象存储文件列表、上传与删除 · `/resource/oss` | SysOssController |
| `system/oss/config.vue` | `system/ossConfig` | 存储服务参数和默认配置 · `/resource/oss/config` | SysOssConfigController |
| `@layout/components/notice` | `system/message` | 系统、公告、工作流消息盒子 · `/resource/message/box` | SysMessageController |
| `monitor/cache` | `monitor/cache` | Redis 运行信息与缓存监控 · `/monitor/cache` | CacheController |
| `monitor/logininfo` | `monitor/logininfo` | 登录日志查询、清理和解锁 · `/monitor/loginInfo` | SysLoginInfoController |
| `monitor/online` | `monitor/online` | 在线会话、设备查询与下线 · `/monitor/online` | SysUserOnlineController |
| `monitor/operlog` | `monitor/operlog` | 操作审计列表和详情弹窗 · `/monitor/operlog` | SysOperlogController |
| `tool/gen` | `tool/gen` | 导入数据库表、编辑配置、同步和预览代码 · `/tool/gen` | GenController |
| `workflow/category` | `workflow/category` | 流程分类树维护 · `/workflow/category` | FlwCategoryController |
| `workflow/processDefinition` | `workflow/definition` | 定义导入、设计、复制、发布和启停 · `/workflow/definition` | FlwDefinitionController |
| `workflow/processInstance` | `workflow/instance` | 运行及历史实例、变量、撤回与作废 · `/workflow/instance` | FlwInstanceController |
| `workflow/task` | `workflow/task` | 我的待办、已办、抄送、我发起的及全部待办 · `/workflow/task、/workflow/instance` | FlwTaskController、FlwInstanceController |
| `workflow/leave` | `workflow/leave` | 请假单列表、表单和提交审批 · `/workflow/leave` | TestLeaveController |
| `workflow/spel` | `workflow/spel` | 维护流程可用的 SpEL 表达式 · `/workflow/spel` | FlwSpelController |
| `workflow/timer` | `workflow/timer` | 事件等待列表、汇总、恢复及定时触发 · `/workflow/eventWait` | FlwEventWaitController |
| `ai/chat` | `ai/agent` | 注册当前 AI 用户后嵌入聊天界面 · `/snail-ai/user/register` | SnailAiController |
| `demo/demo` | `demo/demo` | 普通分页 CRUD、导入导出示例 · `/demo/demo` | TestDemoController |
| `demo/tree` | `demo/tree` | 层级数据与树形表格示例 · `/demo/tree` | TestTreeController |

登录注册调用 `src/api/login.ts`，动态菜单调用 `src/api/menu.ts`。消息盒子被布局组件使用，工作流 `workflowCommon` 只做页面跳转。监控里的 admin、snailjob、snailai 组件使用环境变量嵌入控制台，初始化 SQL 还包含直接外链。

### 常用复用组件

| 交互 | 查找位置 |
| --- | --- |
| 列表页 | `useLoading`、`useSearchReset`、`useDateRangeQuery`、`useTableSelection`、`Pagination`、`RightToolbar`。 |
| 树结构与弹窗 | `useTreeTableExpand`、`useTreeCollapsed`、`TreePanel`、`useDialogState`、`useFormDialog`。 |
| 选择与表单 | `UserSelect`、`RoleSelect`、`DictTag`、`IconSelect`、`Editor`。 |
| 文件与页面 | `FileUpload`、`ImageUpload`、`ImagePreview`、`iFrame`、`ParentView`。 |
| 流程 | `components/Process` 下有审批按钮、流程图、审批记录、提交确认和干预组件。 |
| 构建与样式 | `vite/plugins` 负责自动导入等构建能力，`uno.config.ts` 定义原子样式设置。`assets/styles/tokens` 维护主题，`vendors/element-plus` 改造组件表现。 |

<a id="ops"></a>

## 08　四套数据库、配置与部署

`script/config/nacos/datasource.yml` 统一声明数据库连接，服务配置引用相应条目。默认 system、resource 和 gen 共享 ry-cloud。按进程拆服务并不自动获得数据库隔离。

| MySQL 初始化文件 | 建表数 | 用途 |
| --- | --- | --- |
| `script/sql/ry-cloud.sql` | 25 | 平台及生成器。system、resource、gen 的主数据源共用此库，还含 demo 表。 |
| `script/sql/ry-workflow.sql` | 13 | 流程引擎、分类、表达式、业务扩展与请假示例。 |
| `script/sql/ry-job.sql` | 23 | 调度任务、执行记录、重试、通知、工作流和控制台账户。 |
| `script/sql/ry-ai.sql` | 23 | 用户、应用、智能体、模型、会话、检索文档、MCP、技能与资源。 |

### 按表查功能

| 库 | 业务范围 | 表名 |
| --- | --- | --- |
| `ry-cloud` | 组织、人员与授权 | `sys_user`、`sys_dept`、`sys_post`、`sys_role`、`sys_menu`、`sys_user_role`、`sys_role_menu`、`sys_role_dept`、`sys_user_post` |
| `ry-cloud` | 账号来源与平台参数 | `sys_social`、`sys_client`、`sys_dict_type`、`sys_dict_data`、`sys_config` |
| `ry-cloud` | 审计、公告、消息、文件 | `sys_oper_log`、`sys_login_info`、`sys_notice`、`sys_message`、`sys_oss`、`sys_oss_config` |
| `ry-cloud` | 生成器、演示与事务支持 | `gen_table`、`gen_table_column`、`test_demo`、`test_tree`、`undo_log` |
| `ry-workflow` | 定义、分类、节点和表达式 | `flow_definition`、`flow_category`、`flow_node`、`flow_skip`、`flow_spel` |
| `ry-workflow` | 执行、任务、等待、业务与事务 | `flow_instance`、`flow_task`、`flow_his_task`、`flow_user`、`flow_event_wait`、`flow_instance_biz_ext`、`test_leave`、`undo_log` |
| `ry-job` | 调度、执行、汇总、工作流 | `sj_job`、`sj_job_log_message`、`sj_job_task`、`sj_job_task_batch`、`sj_job_summary`、`sj_workflow`、`sj_workflow_node`、`sj_workflow_task_batch`、`sj_job_executor` |
| `ry-job` | 失败重试与死信 | `sj_retry_dead_letter`、`sj_retry`、`sj_retry_task`、`sj_retry_task_log_message`、`sj_retry_scene_config`、`sj_retry_summary` |
| `ry-job` | 组、节点、账号、通知和锁 | `sj_namespace`、`sj_group_config`、`sj_notify_config`、`sj_notify_recipient`、`sj_server_node`、`sj_distributed_lock`、`sj_system_user`、`sj_system_user_permission` |
| `ry-ai` | 模型、智能体、使用量与对话 | `sai_model_provider`、`sai_model_config`、`sai_model_usage_stat`、`sai_agent`、`sai_agent_conversation`、`sai_agent_conversation_record`、`sai_agent_usage_stat`、`sai_agent_mcp_server`、`sai_agent_skill` |
| `ry-ai` | 知识库、文档、切块、工具与技能 | `sai_rag`、`sai_rag_document`、`sai_rag_document_image`、`sai_rag_chunk`、`sai_mcp_server`、`sai_skill`、`sai_skill_file` |
| `ry-ai` | 账户、应用、节点、存储和资源 | `sai_user`、`sai_openapi_user`、`sai_user_agent`、`sai_app`、`sai_client_node`、`sai_store_instance`、`sai_resource` |

以上按 CREATE TABLE 语句统计，共 84 项，两个库分别定义了 `undo_log`。`script/sql/postgres` 有四套方言脚本，`oracle` 有三套，`update` 提供 6.0.0 到 6.1.0 的升级脚本。目录中存在其他方言脚本不代表当前运行连接已切换。

### 两份 Compose 的使用场景

| 配置 | 覆盖范围 | 注意事项 |
| --- | --- | --- |
| `compose.white-wms.yaml` | 本机开发。常驻 MySQL、Redis、Nacos，另有一次性 setup。仅监听本机回环地址。 | 数据库端口 3306，Redis 6379，Nacos 8848 与 9848，控制台 18080。Java 应用和前端另行启动。 |
| `White-WMS/script/docker/docker-compose.yml` | 完整部署模板，共 30 个服务定义，含 11 个带 Dockerfile 的应用，以及数据库、代理、监控和消息等组件。 | 多处使用 host 网络与 /docker 下的宿主机挂载。部署前要核对环境、目录、数据库与配置中心。两套示例应用未列入此编排。 |
| `White-WMS/script/docker/database.yml` | Oracle 和两个 PostgreSQL 服务示例。 | 按方言、驱动、数据源与脚本选用。 |

### 本地开发最小实用组合

1. 工作区根目录的一次性命令为 `docker compose -f compose.white-wms.yaml run --rm setup`。依赖容器会启动。MySQL 在空数据卷首次初始化时执行 `ry-cloud.sql`。已有数据卷不会因重启自动补表。
2. `setup` 从 `script/config/nacos` 读取 `application-common.yml`、`datasource.yml`、`ruoyi-system.yml`、`ruoyi-resource.yml`、`ruoyi-auth.yml` 和 `ruoyi-gateway.yml`。它仅在 public / DEFAULT_GROUP 中补缺失项，已有配置保持原值。
3. 在后端用 JDK 25 启动 System、Resource、Auth、Gateway 四个入口，先提供用户与资源能力，再联调认证和网关。这个顺序是便于排错的建议。前端按 `package.json` 使用支持的 Node 版本和 pnpm，安装依赖后用 `pnpm dev`，开发端口配置为 80。
4. 按需扩展。代码生成需增加 gen 配置及服务。审批需增加 workflow 配置、库表及服务。调度或 AI 各需相应服务端、应用配置及其数据库。文件上传还要有有效的对象存储配置。

后端容器构建先在后端仓库执行 `.\mvnw.cmd -DskipTests package`，再构建镜像。各应用的 Dockerfile 使用对应 `target/*.jar`。前端 `pnpm build` 默认输出 dist，部署模板把宿主机 `/docker/nginx/html` 映射到 Nginx 静态目录。页面路由回退到 index.html，`/prod-api/` 反代至网关并关闭缓冲。

### 部署目录中的其他组件

| 职责 | Compose 服务名 | 怎么看 |
| --- | --- | --- |
| 基础资源 | mysql、nacos、redis、minio、seata-server、nginx-web | 主库、注册配置、共享缓存、对象存储、事务协调及 Web 入口。 |
| 业务与入口 | ruoyi-gateway、ruoyi-auth、ruoyi-system、ruoyi-resource、ruoyi-gen、ruoyi-job、ruoyi-workflow、ruoyi-ai | 构建上下文指向后端各应用所在目录。 |
| 控制台 | ruoyi-monitor、ruoyi-snailjob-server、ruoyi-snailai-server | 分别承担应用监控、定时任务和 AI 服务管理。 |
| 日志、指标与链路 | elasticsearch、kibana、logstash、sky-oap、sky-ui、prometheus、grafana | 对应 ELK、SkyWalking、Prometheus 和 Grafana。采集端、Agent 和面板需按需接入。 |
| 消息服务 | rmqnamesrv、rmqbroker1、rmqconsole、rabbitmq、kafka | 供消息队列集成演示或业务选用。 |
| 数据库代理 | shardingproxy | 连接分片示例和代理配置。 |

### 源码与部署配置中值得核对的差异

| 位置 | 事实与影响 |
| --- | --- |
| Seata | `application-common.yml` 中 `seata.enabled` 为 false。主源码未检出 `@GlobalTransactional`。依赖、拦截器、协调器容器和 undo_log 只说明有接入基础。 |
| Admin 地址 | 前端开发环境 `VITE_APP_MONITOR_ADMIN` 指向 9090 的 /admin/applications。后端 Admin 默认 9100，初始化菜单直接外链到 9100/login。先确认实际使用的是哪一种入口。 |
| AI 聊天页 | 页面先访问 `/snail-ai/user/register`，再请求 `/snail-chat/`。网关白名单提到 `/snail-chat/**` 和 `/api/snail/chat/**`，仓库的 9 条显式路由未包含这两项。应结合运行时路由和 UI 来源确认，单看白名单不能证明转发可用。 |
| IDE 镜像构建 | `.run` 中 ruoyi-nacos 和 ruoyi-seata-server 的配置仍指向已不存在的 ruoyi-visual 子目录。全套 Compose 对这两项使用服务镜像。 |
| 演示与可选功能 | demo 的 Easy-ES、MQTT 和 MCP 客户端示例配置关闭，MCP 服务端示例开启。resource 示例配置启用 SSE、关闭邮件。数据库脚本中的菜单不会替你启动对应服务。 |

<a id="reading"></a>

## 09　按开发任务选择阅读起点

| 想弄清的问题 | 建议阅读顺序 |
| --- | --- |
| 一个最小 CRUD 怎么写 | `views/demo/demo` → `api/demo/demo` → `TestDemoController` → `TestDemoServiceImpl` → `TestDemoMapper`。然后对照 `demo/tree` 的层级数据。 |
| 如何把权限加到列表 | `SysUserController` → `SysUserMapper` → `DataPermissionAdvice` → `PlusDataPermissionInterceptor` → `PlusDataPermissionHandler`。 |
| 跨服务怎么调 | `PasswordAuthStrategy` → `RemoteUserService` → `RemoteUserServiceImpl`。在 IDEA 按接口查实现，再查引用。 |
| SSE 多节点怎么发 | `SysNoticeController` → `RemoteMessageServiceImpl` → `PushHelper` → `MessageTopicListener` → `SseEmitterSessionManager` → `src/utils/push.ts`。 |
| 怎么给单据接审批 | `TestLeaveServiceImpl` → `WorkflowServiceImpl` → `FlwTaskServiceImpl` → `task-chain.el.xml` → `WorkflowGlobalListener`。 |
| 如何调整生成模板 | `GenTableServiceImpl` → `TemplateEngineUtils` → `src/main/resources/fm`。页面实际风格再看现有业务页面和 hooks。 |

### 示例设计　以后增加库位管理

以下路径是设计建议，不计入现有项目。若后续需要独立的仓储服务，可先用“库位列表”验证业务分层、权限与路由。是否拆成多个仓储服务再根据业务事务边界决定。

| 层次 | 可以新增的内容 |
| --- | --- |
| 服务 | 在 `ruoyi-modules` 下增加 `ruoyi-wms`，在其父 POM 注册。约定服务名、独立端口、数据源与 Nacos 配置，网关加入 `/wms/**` 并裁剪一段。 |
| 业务代码 | 以 `LocationController`、`LocationServiceImpl`、`LocationMapper` 为主线，实体、BO、VO 放入对应 domain 子包，约定 `wms:location:list` 权限。 |
| 前端 | `src/views/wms/location/index.vue` 与 `src/api/wms/location/{index,types}.ts` 配套。动态菜单组件标识可用 `wms/location/index`，请求可用 `/wms/location/list`。 |
| 权限与接口 | 菜单、按钮、角色授权和仓库范围分别建模。现有部门范围能否代表可访问仓库要结合业务确认。只有存在跨服务调用方时，再提取 `ruoyi-api-wms`。 |
| 库存业务 | 库位主数据可参考 CRUD。库存变化建议另建流水并设计业务单号幂等、并发更新、事务和对账规则。现有脚手架未实现这些库存规则。 |

<a id="endpoints"></a>

## 10　HTTP 方法与权限索引

从 54 个主源码 REST 控制器提取显式的 GET、POST、PUT、DELETE 等方法映射，按当前网关规则组合为 292 条方法与路径记录。同一方法声明多条路径时分开列出。TestBusController 当前没有方法映射。此表不枚举依赖包内部接口、运行时生成路由及其他条件装配结果。

路径省略 `/dev-api` 或 `/prod-api`。monitor 应用的两条记录为 9100 端口上的直接路径。SSE 采用资源服务模板配置的 `/message`。权限列只展示方法附近直接声明的 `@SaCheckPermission`，空白或横线不代表匿名开放。

### ruoyi-ai　·　1 条

| 方法 | 访问路径 | 控制器方法 | 方法权限声明 |
| --- | --- | --- | --- |
| POST | `/snail-ai/user/register` | `SnailAiController.registerCurrentUser` | — |

### ruoyi-auth　·　7 条

| 方法 | 访问路径 | 控制器方法 | 方法权限声明 |
| --- | --- | --- | --- |
| GET | `/auth/binding/{source}` | `TokenController.authBinding` | — |
| GET | `/auth/code` | `CaptchaController.getCode` | — |
| POST | `/auth/login` | `TokenController.login` | — |
| POST | `/auth/logout` | `TokenController.logout` | — |
| POST | `/auth/register` | `TokenController.register` | — |
| POST | `/auth/social/callback` | `TokenController.socialCallback` | — |
| DELETE | `/auth/unlock/{socialId}` | `TokenController.unlockSocial` | — |

### ruoyi-demo　·　71 条

| 方法 | 访问路径 | 控制器方法 | 方法权限声明 |
| --- | --- | --- | --- |
| DELETE | `/demo/batch` | `TestBatchController.remove` | — |
| POST | `/demo/batch/add` | `TestBatchController.add` | — |
| POST | `/demo/batch/addOrUpdate` | `TestBatchController.addOrUpdate` | — |
| GET | `/demo/cache/test1` | `RedisCacheController.test1` | — |
| GET | `/demo/cache/test2` | `RedisCacheController.test2` | — |
| GET | `/demo/cache/test3` | `RedisCacheController.test3` | — |
| GET | `/demo/cache/test6` | `RedisCacheController.test6` | — |
| POST | `/demo/demo` | `TestDemoController.add` | `demo:demo:add` |
| PUT | `/demo/demo` | `TestDemoController.edit` | `demo:demo:edit` |
| GET | `/demo/demo/{id}` | `TestDemoController.getInfo` | `demo:demo:query` |
| DELETE | `/demo/demo/{ids}` | `TestDemoController.remove` | `demo:demo:remove` |
| POST | `/demo/demo/export` | `TestDemoController.export` | `demo:demo:export` |
| POST | `/demo/demo/importData` | `TestDemoController.importData` | `demo:demo:import` |
| GET | `/demo/demo/list` | `TestDemoController.list` | `demo:demo:list` |
| GET | `/demo/demo/mcp/receive` | `McpDemoController.receive` | — |
| GET | `/demo/demo/mcp/resource` | `McpDemoController.resource` | — |
| GET | `/demo/demo/mcp/tools` | `McpDemoController.tools` | — |
| GET | `/demo/demo/mqtt/send` | `MqttController.send` | — |
| GET | `/demo/demo/page` | `TestDemoController.page` | `demo:demo:list` |
| GET | `/demo/demo/saTokenDoc/advance/multiPermAnd` | `SaTokenTestController.multiPermAnd` | `value = {system:user:edit, system:log:view}, mode = SaMode.AND` |
| GET | `/demo/demo/saTokenDoc/advance/multiPermOr` | `SaTokenTestController.multiPermOr` | `value = {system:user:add, system:user:delete}, mode = SaMode.OR` |
| GET | `/demo/demo/saTokenDoc/advance/multiRoleAnd` | `SaTokenTestController.multiRoleAnd` | — |
| GET | `/demo/demo/saTokenDoc/advance/multiRoleOr` | `SaTokenTestController.multiRoleOr` | — |
| GET | `/demo/demo/saTokenDoc/advanced/mixRolePermAnd` | `SaTokenTestController.mixRolePermAnd` | `system:user:all` |
| GET | `/demo/demo/saTokenDoc/advanced/mixRolePermOr` | `SaTokenTestController.mixRolePermOr` | `value = {system:manage}, mode = SaMode.OR` |
| GET | `/demo/demo/saTokenDoc/advanced/permWildcardPrefix` | `SaTokenTestController.permWildcardPrefix` | `system:user:*` |
| GET | `/demo/demo/saTokenDoc/advanced/permWithOrRole` | `SaTokenTestController.permWithOrRole` | `value = system:user:export, orRole = {admin, operator}` |
| GET | `/demo/demo/saTokenDoc/advanced/roleWildcardPrefix` | `SaTokenTestController.roleWildcardPrefix` | — |
| GET | `/demo/demo/saTokenDoc/basic/ignoreAll` | `SaTokenTestController.ignoreAll` | — |
| GET | `/demo/demo/saTokenDoc/basic/loginOnly` | `SaTokenTestController.loginOnly` | — |
| GET | `/demo/demo/saTokenDoc/basic/singlePermission` | `SaTokenTestController.singlePermission` | `system:user:view` |
| GET | `/demo/demo/saTokenDoc/basic/singleRole` | `SaTokenTestController.singleRole` | — |
| GET | `/demo/demo/saTokenDoc/special/ignoreOverride` | `SaTokenTestController.ignoreOverride` | — |
| GET | `/demo/demo/saTokenDoc/special/loginTypeSpecify` | `SaTokenTestController.loginTypeSpecify` | — |
| GET | `/demo/demo/saTokenDoc/special/tempPermission` | `SaTokenTestController.tempPermission` | `system:temp:test` |
| GET | `/demo/encrypt` | `TestEncryptController.test` | — |
| DELETE | `/demo/es/delete/{id}` | `EsCrudController.delete` | — |
| POST | `/demo/es/insert` | `EsCrudController.insert` | — |
| GET | `/demo/es/search` | `EsCrudController.search` | — |
| GET | `/demo/es/select` | `EsCrudController.select` | — |
| PUT | `/demo/es/update` | `EsCrudController.update` | — |
| GET | `/demo/excel/customExport` | `TestExcelController.customExport` | — |
| GET | `/demo/excel/exportTemplateMuliti` | `TestExcelController.exportTemplateMuliti` | — |
| GET | `/demo/excel/exportTemplateMultiSheet` | `TestExcelController.exportTemplateMultiSheet` | — |
| GET | `/demo/excel/exportTemplateOne` | `TestExcelController.exportTemplateOne` | — |
| GET | `/demo/excel/exportWithOptions` | `TestExcelController.exportWithOptions` | — |
| POST | `/demo/excel/importWithOptions` | `TestExcelController.importWithOptions` | — |
| GET | `/demo/i18n` | `TestI18nController.get` | — |
| GET | `/demo/i18n/test1` | `TestI18nController.test1` | — |
| GET | `/demo/i18n/test2` | `TestI18nController.test2` | — |
| GET | `/demo/mail/sendMessageWithAttachment` | `MailSendController.sendMessageWithAttachment` | — |
| GET | `/demo/mail/sendMessageWithAttachments` | `MailSendController.sendMessageWithAttachments` | — |
| GET | `/demo/mail/sendSimpleMessage` | `MailSendController.sendSimpleMessage` | — |
| GET | `/demo/redis/pubsub/pub` | `RedisPubSubController.pub` | — |
| GET | `/demo/redis/pubsub/sub` | `RedisPubSubController.sub` | — |
| GET | `/demo/redisLock/testLock4j` | `RedisLockController.testLock4j` | — |
| GET | `/demo/redisLock/testLock4jLockTemplate` | `RedisLockController.testLock4jLockTemplate` | — |
| GET | `/demo/sensitive/test` | `TestSensitiveController.test` | — |
| GET | `/demo/sharding/insert` | `TestShardingController.insert` | — |
| GET | `/demo/sharding/page` | `TestShardingController.page` | — |
| GET | `/demo/sms/addBlacklist` | `SmsController.addBlacklist` | — |
| GET | `/demo/sms/removeBlacklist` | `SmsController.removeBlacklist` | — |
| GET | `/demo/sms/sendAliyun` | `SmsController.sendAliyun` | — |
| GET | `/demo/sms/sendTencent` | `SmsController.sendTencent` | — |
| POST | `/demo/swagger/demo/upload` | `Swagger3DemoController.upload` | — |
| POST | `/demo/tree` | `TestTreeController.add` | `demo:tree:add` |
| PUT | `/demo/tree` | `TestTreeController.edit` | `demo:tree:edit` |
| GET | `/demo/tree/{id}` | `TestTreeController.getInfo` | `demo:tree:query` |
| DELETE | `/demo/tree/{ids}` | `TestTreeController.remove` | `demo:tree:remove` |
| GET | `/demo/tree/export` | `TestTreeController.export` | `demo:tree:export` |
| GET | `/demo/tree/list` | `TestTreeController.list` | `demo:tree:list` |

### ruoyi-gen　·　12 条

| 方法 | 访问路径 | 控制器方法 | 方法权限声明 |
| --- | --- | --- | --- |
| PUT | `/tool/gen` | `GenController.editSave` | `tool:gen:edit` |
| GET | `/tool/gen/{tableId}` | `GenController.getInfo` | `tool:gen:query` |
| DELETE | `/tool/gen/{tableIds}` | `GenController.remove` | `tool:gen:remove` |
| GET | `/tool/gen/batchGenCode` | `GenController.batchGenCode` | `tool:gen:code` |
| GET | `/tool/gen/column/{tableId}` | `GenController.columnList` | `tool:gen:list` |
| GET | `/tool/gen/db/list` | `GenController.dataList` | `tool:gen:list` |
| GET | `/tool/gen/download/{tableId}` | `GenController.download` | `tool:gen:code` |
| GET | `/tool/gen/getDataNames` | `GenController.getCurrentDataSourceNameList` | `tool:gen:list` |
| POST | `/tool/gen/importTable` | `GenController.importTableSave` | `tool:gen:import` |
| GET | `/tool/gen/list` | `GenController.genList` | `tool:gen:list` |
| GET | `/tool/gen/preview/{tableId}` | `GenController.preview` | `tool:gen:preview` |
| GET | `/tool/gen/synchDb/{tableId}` | `GenController.synchDb` | `tool:gen:edit` |

### ruoyi-monitor　·　2 条

| 方法 | 访问路径 | 控制器方法 | 方法权限声明 |
| --- | --- | --- | --- |
| POST | `/actuator/prometheus/alerts` | `PrometheusController.alerts` | — |
| GET | `/actuator/prometheus/sd` | `PrometheusController.sd` | — |

### ruoyi-resource　·　16 条

| 方法 | 访问路径 | 控制器方法 | 方法权限声明 |
| --- | --- | --- | --- |
| GET | `/resource/email/code` | `SysEmailController.emailCode` | — |
| GET | `/resource/message` | `SseController.connect` | — |
| GET | `/resource/message/box` | `SysMessageController.getBox` | — |
| GET | `/resource/message/close` | `SseController.close` | — |
| DELETE | `/resource/oss/{ossIds}` | `SysOssController.remove` | `system:oss:remove` |
| POST | `/resource/oss/config` | `SysOssConfigController.add` | `system:ossConfig:add` |
| PUT | `/resource/oss/config` | `SysOssConfigController.edit` | `system:ossConfig:edit` |
| GET | `/resource/oss/config/{ossConfigId}` | `SysOssConfigController.getInfo` | `system:ossConfig:list` |
| DELETE | `/resource/oss/config/{ossConfigIds}` | `SysOssConfigController.remove` | `system:ossConfig:remove` |
| PUT | `/resource/oss/config/changeStatus` | `SysOssConfigController.changeStatus` | `system:ossConfig:edit` |
| GET | `/resource/oss/config/list` | `SysOssConfigController.list` | `system:ossConfig:list` |
| GET | `/resource/oss/download/{ossId}` | `SysOssController.download` | `system:oss:download` |
| GET | `/resource/oss/list` | `SysOssController.list` | `system:oss:list` |
| GET | `/resource/oss/listByIds/{ossIds}` | `SysOssController.listByIds` | `system:oss:query` |
| POST | `/resource/oss/upload` | `SysOssController.upload` | `system:oss:upload` |
| GET | `/resource/sms/code` | `SysSmsController.smsCaptcha` | — |

### ruoyi-system　·　111 条

| 方法 | 访问路径 | 控制器方法 | 方法权限声明 |
| --- | --- | --- | --- |
| GET | `/monitor/cache` | `CacheController.getInfo` | `monitor:cache:list` |
| DELETE | `/monitor/loginInfo/{infoIds}` | `SysLoginInfoController.remove` | `monitor:logininfo:remove` |
| DELETE | `/monitor/loginInfo/clean` | `SysLoginInfoController.clean` | `monitor:logininfo:remove` |
| POST | `/monitor/loginInfo/export` | `SysLoginInfoController.export` | `monitor:logininfo:export` |
| GET | `/monitor/loginInfo/list` | `SysLoginInfoController.list` | `monitor:logininfo:list` |
| GET | `/monitor/loginInfo/unlock/{userName}` | `SysLoginInfoController.unlock` | `monitor:logininfo:unlock` |
| GET | `/monitor/online` | `SysUserOnlineController.getInfo` | — |
| DELETE | `/monitor/online/{tokenId}` | `SysUserOnlineController.forceLogout` | `monitor:online:forceLogout` |
| GET | `/monitor/online/list` | `SysUserOnlineController.list` | `monitor:online:list` |
| DELETE | `/monitor/online/myself/{tokenId}` | `SysUserOnlineController.remove` | — |
| DELETE | `/monitor/operlog/{operIds}` | `SysOperlogController.remove` | `monitor:operlog:remove` |
| DELETE | `/monitor/operlog/clean` | `SysOperlogController.clean` | `monitor:operlog:remove` |
| POST | `/monitor/operlog/export` | `SysOperlogController.export` | `monitor:operlog:export` |
| GET | `/monitor/operlog/list` | `SysOperlogController.list` | `monitor:operlog:list` |
| POST | `/system/client` | `SysClientController.add` | `system:client:add` |
| PUT | `/system/client` | `SysClientController.edit` | `system:client:edit` |
| GET | `/system/client/{id}` | `SysClientController.getInfo` | `system:client:query` |
| DELETE | `/system/client/{ids}` | `SysClientController.remove` | `system:client:remove` |
| PUT | `/system/client/changeStatus` | `SysClientController.changeStatus` | `system:client:edit` |
| POST | `/system/client/export` | `SysClientController.export` | `system:client:export` |
| GET | `/system/client/list` | `SysClientController.list` | `system:client:list` |
| POST | `/system/config` | `SysConfigController.add` | `system:config:add` |
| PUT | `/system/config` | `SysConfigController.edit` | `system:config:edit` |
| GET | `/system/config/{configId}` | `SysConfigController.getInfo` | `system:config:query` |
| DELETE | `/system/config/{configIds}` | `SysConfigController.remove` | `system:config:remove` |
| GET | `/system/config/configKey/{configKey}` | `SysConfigController.getConfigKey` | — |
| POST | `/system/config/export` | `SysConfigController.export` | `system:config:export` |
| GET | `/system/config/list` | `SysConfigController.list` | `system:config:list` |
| DELETE | `/system/config/refreshCache` | `SysConfigController.refreshCache` | `system:config:remove` |
| PUT | `/system/config/updateByKey` | `SysConfigController.updateByKey` | `system:config:edit` |
| POST | `/system/dept` | `SysDeptController.add` | `system:dept:add` |
| PUT | `/system/dept` | `SysDeptController.edit` | `system:dept:edit` |
| DELETE | `/system/dept/{deptId}` | `SysDeptController.remove` | `system:dept:remove` |
| GET | `/system/dept/{deptId}` | `SysDeptController.getInfo` | `system:dept:query` |
| GET | `/system/dept/list` | `SysDeptController.list` | `system:dept:list` |
| GET | `/system/dept/list/exclude/{deptId}` | `SysDeptController.excludeChild` | `system:dept:list` |
| GET | `/system/dept/optionselect` | `SysDeptController.optionselect` | `system:dept:query` |
| POST | `/system/dict/data` | `SysDictDataController.add` | `system:dict:add` |
| PUT | `/system/dict/data` | `SysDictDataController.edit` | `system:dict:edit` |
| GET | `/system/dict/data/{dictCode}` | `SysDictDataController.getInfo` | `system:dict:query` |
| DELETE | `/system/dict/data/{dictCodes}` | `SysDictDataController.remove` | `system:dict:remove` |
| POST | `/system/dict/data/export` | `SysDictDataController.export` | `system:dict:export` |
| GET | `/system/dict/data/list` | `SysDictDataController.list` | `system:dict:list` |
| GET | `/system/dict/data/type/{dictType}` | `SysDictDataController.dictType` | — |
| POST | `/system/dict/type` | `SysDictTypeController.add` | `system:dict:add` |
| PUT | `/system/dict/type` | `SysDictTypeController.edit` | `system:dict:edit` |
| GET | `/system/dict/type/{dictId}` | `SysDictTypeController.getInfo` | `system:dict:query` |
| DELETE | `/system/dict/type/{dictIds}` | `SysDictTypeController.remove` | `system:dict:remove` |
| POST | `/system/dict/type/export` | `SysDictTypeController.export` | `system:dict:export` |
| GET | `/system/dict/type/list` | `SysDictTypeController.list` | `system:dict:list` |
| GET | `/system/dict/type/optionselect` | `SysDictTypeController.optionselect` | — |
| DELETE | `/system/dict/type/refreshCache` | `SysDictTypeController.refreshCache` | `system:dict:remove` |
| POST | `/system/menu` | `SysMenuController.add` | `system:menu:add` |
| PUT | `/system/menu` | `SysMenuController.edit` | `system:menu:edit` |
| DELETE | `/system/menu/{menuId}` | `SysMenuController.remove` | `system:menu:remove` |
| GET | `/system/menu/{menuId}` | `SysMenuController.getInfo` | `system:menu:query` |
| DELETE | `/system/menu/cascade/{menuIds}` | `SysMenuController.remove` | `system:menu:remove` |
| GET | `/system/menu/getRouters` | `SysMenuController.getRouters` | — |
| GET | `/system/menu/list` | `SysMenuController.list` | `system:menu:list` |
| GET | `/system/menu/roleMenuTreeselect/{roleId}` | `SysMenuController.roleMenuTreeselect` | `system:menu:query` |
| GET | `/system/menu/treeselect` | `SysMenuController.treeselect` | `system:menu:query` |
| POST | `/system/notice` | `SysNoticeController.add` | `system:notice:add` |
| PUT | `/system/notice` | `SysNoticeController.edit` | `system:notice:edit` |
| GET | `/system/notice/{noticeId}` | `SysNoticeController.getInfo` | `system:notice:query` |
| DELETE | `/system/notice/{noticeIds}` | `SysNoticeController.remove` | `system:notice:remove` |
| GET | `/system/notice/list` | `SysNoticeController.list` | `system:notice:list` |
| POST | `/system/post` | `SysPostController.add` | `system:post:add` |
| PUT | `/system/post` | `SysPostController.edit` | `system:post:edit` |
| GET | `/system/post/{postId}` | `SysPostController.getInfo` | `system:post:query` |
| DELETE | `/system/post/{postIds}` | `SysPostController.remove` | `system:post:remove` |
| GET | `/system/post/deptTree` | `SysPostController.deptTree` | `system:post:list` |
| POST | `/system/post/export` | `SysPostController.export` | `system:post:export` |
| GET | `/system/post/list` | `SysPostController.list` | `system:post:list` |
| GET | `/system/post/optionselect` | `SysPostController.optionselect` | `system:post:query` |
| POST | `/system/role` | `SysRoleController.add` | `system:role:add` |
| PUT | `/system/role` | `SysRoleController.edit` | `system:role:edit` |
| GET | `/system/role/{roleId}` | `SysRoleController.getInfo` | `system:role:query` |
| DELETE | `/system/role/{roleIds}` | `SysRoleController.remove` | `system:role:remove` |
| GET | `/system/role/authUser/allocatedList` | `SysRoleController.allocatedList` | `system:role:list` |
| PUT | `/system/role/authUser/cancel` | `SysRoleController.cancelAuthUser` | `system:role:edit` |
| PUT | `/system/role/authUser/cancelAll` | `SysRoleController.cancelAuthUserAll` | `system:role:edit` |
| PUT | `/system/role/authUser/selectAll` | `SysRoleController.selectAuthUserAll` | `system:role:edit` |
| GET | `/system/role/authUser/unallocatedList` | `SysRoleController.unallocatedList` | `system:role:list` |
| PUT | `/system/role/changeStatus` | `SysRoleController.changeStatus` | `system:role:edit` |
| GET | `/system/role/deptTree/{roleId}` | `SysRoleController.roleDeptTreeselect` | `system:role:list` |
| POST | `/system/role/export` | `SysRoleController.export` | `system:role:export` |
| GET | `/system/role/list` | `SysRoleController.list` | `system:role:list` |
| GET | `/system/role/optionselect` | `SysRoleController.optionselect` | `system:role:query` |
| PUT | `/system/role/permission` | `SysRoleController.editPermission` | `system:role:edit` |
| GET | `/system/social/list` | `SysSocialController.list` | — |
| POST | `/system/user` | `SysUserController.add` | `system:user:add` |
| PUT | `/system/user` | `SysUserController.edit` | `system:user:edit` |
| GET | `/system/user/` | `SysUserController.getInfo` | `system:user:query` |
| GET | `/system/user/{userId}` | `SysUserController.getInfo` | `system:user:query` |
| DELETE | `/system/user/{userIds}` | `SysUserController.remove` | `system:user:remove` |
| PUT | `/system/user/authRole` | `SysUserController.insertAuthRole` | `system:user:edit` |
| GET | `/system/user/authRole/{userId}` | `SysUserController.authRole` | `system:user:query` |
| PUT | `/system/user/changeStatus` | `SysUserController.changeStatus` | `system:user:edit` |
| GET | `/system/user/deptTree` | `SysUserController.deptTree` | `system:user:list` |
| POST | `/system/user/export` | `SysUserController.export` | `system:user:export` |
| GET | `/system/user/getInfo` | `SysUserController.getInfo` | — |
| POST | `/system/user/importData` | `SysUserController.importData` | `system:user:import` |
| POST | `/system/user/importTemplate` | `SysUserController.importTemplate` | — |
| GET | `/system/user/list` | `SysUserController.list` | `system:user:list` |
| GET | `/system/user/list/dept/{deptId}` | `SysUserController.listByDept` | `system:user:list` |
| GET | `/system/user/optionselect` | `SysUserController.optionselect` | `system:user:query` |
| GET | `/system/user/profile` | `SysProfileController.profile` | — |
| PUT | `/system/user/profile` | `SysProfileController.updateProfile` | — |
| PUT | `/system/user/profile/updatePwd` | `SysProfileController.updatePwd` | — |
| PUT | `/system/user/resetPwd` | `SysUserController.resetPwd` | `system:user:resetPwd` |
| GET | `/system/user/unlock/{userId}` | `SysUserController.unlock` | `system:user:edit` |

### ruoyi-test-mq　·　5 条

| 方法 | 访问路径 | 控制器方法 | 方法权限声明 |
| --- | --- | --- | --- |
| GET | `/test-mq/kafka/send` | `PushMessageController.kafkaSend` | — |
| GET | `/test-mq/rabbit/send` | `PushMessageController.rabbitSend` | — |
| GET | `/test-mq/rabbit/sendDelay` | `PushMessageController.rabbitSendDelay` | — |
| GET | `/test-mq/rocket/send` | `PushMessageController.rocketSend` | — |
| GET | `/test-mq/rocket/transaction` | `PushMessageController.rocketTransaction` | — |

### ruoyi-workflow　·　67 条

| 方法 | 访问路径 | 控制器方法 | 方法权限声明 |
| --- | --- | --- | --- |
| POST | `/workflow/category` | `FlwCategoryController.add` | `workflow:category:add` |
| PUT | `/workflow/category` | `FlwCategoryController.edit` | `workflow:category:edit` |
| DELETE | `/workflow/category/{categoryId}` | `FlwCategoryController.remove` | `workflow:category:remove` |
| GET | `/workflow/category/{categoryId}` | `FlwCategoryController.getInfo` | `workflow:category:query` |
| GET | `/workflow/category/categoryTree` | `FlwCategoryController.categoryTree` | — |
| POST | `/workflow/category/export` | `FlwCategoryController.export` | `workflow:category:export` |
| GET | `/workflow/category/list` | `FlwCategoryController.list` | `workflow:category:list` |
| POST | `/workflow/definition` | `FlwDefinitionController.add` | `workflow:definition:add` |
| PUT | `/workflow/definition` | `FlwDefinitionController.edit` | `workflow:definition:edit` |
| GET | `/workflow/definition/{id}` | `FlwDefinitionController.getInfo` | `workflow:definition:query` |
| DELETE | `/workflow/definition/{ids}` | `FlwDefinitionController.remove` | `workflow:definition:remove` |
| PUT | `/workflow/definition/active/{id}` | `FlwDefinitionController.active` | `workflow:definition:active` |
| POST | `/workflow/definition/copy/{id}` | `FlwDefinitionController.copy` | `workflow:definition:copy` |
| POST | `/workflow/definition/exportDef/{id}` | `FlwDefinitionController.exportDef` | `workflow:definition:export` |
| POST | `/workflow/definition/importDef` | `FlwDefinitionController.importDef` | `workflow:definition:import` |
| GET | `/workflow/definition/list` | `FlwDefinitionController.list` | `workflow:definition:list` |
| PUT | `/workflow/definition/publish/{id}` | `FlwDefinitionController.publish` | `workflow:definition:publish` |
| PUT | `/workflow/definition/unPublish/{id}` | `FlwDefinitionController.unPublish` | `workflow:definition:publish` |
| GET | `/workflow/definition/unPublishList` | `FlwDefinitionController.unPublishList` | `workflow:definition:list` |
| GET | `/workflow/definition/xmlString/{id}` | `FlwDefinitionController.xmlString` | `workflow:definition:query` |
| GET | `/workflow/eventWait/{id}` | `FlwEventWaitController.getInfo` | `workflow:eventWait:query` |
| POST | `/workflow/eventWait/{id}/revive` | `FlwEventWaitController.revive` | `workflow:eventWait:trigger` |
| GET | `/workflow/eventWait/list` | `FlwEventWaitController.list` | `workflow:eventWait:list` |
| GET | `/workflow/eventWait/summary` | `FlwEventWaitController.summary` | `workflow:eventWait:list` |
| POST | `/workflow/eventWait/trigger` | `FlwEventWaitController.trigger` | `workflow:eventWait:trigger` |
| PUT | `/workflow/instance/active/{id}` | `FlwInstanceController.active` | `workflow:instance:active` |
| PUT | `/workflow/instance/cancelProcessApply` | `FlwInstanceController.cancelProcessApply` | `workflow:instance:cancel` |
| DELETE | `/workflow/instance/deleteByBusinessIds/{businessIds}` | `FlwInstanceController.deleteByBusinessIds` | `workflow:instance:remove` |
| DELETE | `/workflow/instance/deleteByInstanceIds/{instanceIds}` | `FlwInstanceController.deleteByInstanceIds` | `workflow:instance:remove` |
| DELETE | `/workflow/instance/deleteHisByInstanceIds/{instanceIds}` | `FlwInstanceController.deleteHisByInstanceIds` | `workflow:instance:remove` |
| GET | `/workflow/instance/flowHisTaskList` | `FlwInstanceController.flowHisTaskList` | `workflow:instance:query` |
| GET | `/workflow/instance/flowHisTaskList/{businessId}` | `FlwInstanceController.flowHisTaskList` | `workflow:instance:query` |
| GET | `/workflow/instance/getInfo/{businessId}` | `FlwInstanceController.getInfo` | `workflow:instance:query` |
| GET | `/workflow/instance/instanceVariable/{instanceId}` | `FlwInstanceController.instanceVariable` | `workflow:instance:variableQuery` |
| POST | `/workflow/instance/invalid` | `FlwInstanceController.invalid` | `workflow:instance:invalid` |
| GET | `/workflow/instance/pageByCurrent` | `FlwInstanceController.selectCurrentInstanceList` | `workflow:instance:currentList` |
| GET | `/workflow/instance/pageByFinish` | `FlwInstanceController.selectFinishInstanceList` | `workflow:instance:list` |
| GET | `/workflow/instance/pageByRunning` | `FlwInstanceController.selectRunningInstanceList` | `workflow:instance:list` |
| PUT | `/workflow/instance/updateVariable` | `FlwInstanceController.updateVariable` | `workflow:instance:variable` |
| POST | `/workflow/leave` | `TestLeaveController.add` | `workflow:leave:add` |
| PUT | `/workflow/leave` | `TestLeaveController.edit` | `workflow:leave:edit` |
| GET | `/workflow/leave/{id}` | `TestLeaveController.getInfo` | `workflow:leave:query` |
| DELETE | `/workflow/leave/{ids}` | `TestLeaveController.remove` | `workflow:leave:remove` |
| POST | `/workflow/leave/export` | `TestLeaveController.export` | `workflow:leave:export` |
| GET | `/workflow/leave/list` | `TestLeaveController.list` | `workflow:leave:list` |
| POST | `/workflow/leave/submitAndFlowStart` | `TestLeaveController.submitAndFlowStart` | `workflow:leave:add` |
| POST | `/workflow/spel` | `FlwSpelController.add` | `workflow:spel:add` |
| PUT | `/workflow/spel` | `FlwSpelController.edit` | `workflow:spel:edit` |
| GET | `/workflow/spel/{id}` | `FlwSpelController.getInfo` | `workflow:spel:query` |
| DELETE | `/workflow/spel/{ids}` | `FlwSpelController.remove` | `workflow:spel:remove` |
| GET | `/workflow/spel/list` | `FlwSpelController.list` | `workflow:spel:list` |
| POST | `/workflow/task/backProcess` | `FlwTaskController.backProcess` | — |
| POST | `/workflow/task/completeTask` | `FlwTaskController.completeTask` | — |
| GET | `/workflow/task/currentTaskAllUser/{taskId}` | `FlwTaskController.currentTaskAllUser` | — |
| GET | `/workflow/task/getBackTaskNode/{taskId}/{nowNodeCode}` | `FlwTaskController.getBackTaskNode` | — |
| POST | `/workflow/task/getNextNodeList` | `FlwTaskController.getNextNodeList` | — |
| GET | `/workflow/task/getTask/{taskId}` | `FlwTaskController.getTask` | — |
| GET | `/workflow/task/pageByAllTaskFinish` | `FlwTaskController.pageByAllTaskFinish` | `workflow:task:list` |
| GET | `/workflow/task/pageByAllTaskWait` | `FlwTaskController.pageByAllTaskWait` | `workflow:task:list` |
| GET | `/workflow/task/pageByTaskCopy` | `FlwTaskController.pageByTaskCopy` | — |
| GET | `/workflow/task/pageByTaskFinish` | `FlwTaskController.pageByTaskFinish` | — |
| GET | `/workflow/task/pageByTaskWait` | `FlwTaskController.pageByTaskWait` | — |
| POST | `/workflow/task/startWorkFlow` | `FlwTaskController.startWorkFlow` | — |
| POST | `/workflow/task/taskOperation/{taskOperation}` | `FlwTaskController.taskOperation` | — |
| POST | `/workflow/task/terminationTask` | `FlwTaskController.terminationTask` | — |
| PUT | `/workflow/task/updateAssignee/{userId}` | `FlwTaskController.updateAssignee` | `workflow:task:edit` |
| POST | `/workflow/task/urgeTask` | `FlwTaskController.urgeTask` | `workflow:task:edit` |

<a id="folders"></a>

## 11　逐目录职责与全部跟踪文件

覆盖后端 1,046 个、前端 154 个受版本控制的子目录，另列两个仓库根。路径以所在仓库为起点，本层文件只列直接归属，目录总文件数包含下级。文件名大小写保留源码写法。

> **本地生成内容单列**　`.git/` 保存版本记录，`.idea/` 与 `.idea/inspectionProfiles/` 保存 IDE 设置，`target/` 是 Maven 的编译、生成类和打包结果，`.flattened-pom.xml` 是构建生成的 POM，`node_modules/` 是前端安装依赖。构建生成的 dist 和运行日志如存在也按同一规则处理。以上均不递归列为项目源码。

### White-WMS

#### ruoyi-cloud-plus　构建与依赖管理

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `./` | 后端根目录。根 POM 统一版本、环境和构建流程，mvnw 与 mvnw.cmd 提供 Maven Wrapper，AGENTS.md 记录仓库约定。 | `.editorconfig` `.gitattributes` `.gitignore` `AGENTS.md` `LICENSE` `README.md` `mvnw` `mvnw.cmd` `pom.xml` |

#### 后端工程文件

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `.claude/` | 开发助手的项目规则和分工说明，不参与应用运行。 | — |
| `.claude/agents/` | 按开发任务划分的编程指导文件。 | `backend-cloud.md` `backend-common-infrastructure.md` `backend-crud.md` `backend-engineering.md` `backend-javadoc.md` `backend-module-enhancement.md` `backend-query-permission.md` |
| `.codex/` | 项目内维护的开发约定和参考资料。 | — |
| `.codex/skills/` | 按任务组织开发规范、入口与参考文档。 | — |
| `.codex/skills/ruoyi-plus-ai-coding/` | 编码约定入口及配套参考资料。 | `SKILL.md` |
| `.codex/skills/ruoyi-plus-ai-coding/agents/` | 开发助手的入口描述与界面元数据。 | `openai.yaml` |
| `.codex/skills/ruoyi-plus-ai-coding/references/` | 编码示例与项目约定参考资料。 | `backend.md` `cloud.md` `examples.md` `frontend.md` |
| `.gitee/` | 协作模板，随仓库维护。 | `PULL_REQUEST_TEMPLATE.zh-CN.md` |
| `.gitee/ISSUE_TEMPLATE/` | 缺陷与需求的提交表单及入口设置。 | `bug.yml` `config.yml` `feature.yml` |
| `.mvn/` | Maven Wrapper 的项目级配置。 | — |
| `.mvn/wrapper/` | 指定 Wrapper 下载与 Maven 发行版来源，供根目录 mvnw 和 mvnw.cmd 使用。 | `maven-wrapper.properties` |
| `.run/` | IDEA 的 Docker 镜像构建配置。核对 sourceFilePath 后使用，Nacos、Seata 两条仍指向当前不存在的模块。 | `ruoyi-ai.run.xml` `ruoyi-auth.run.xml` `ruoyi-gateway.run.xml` `ruoyi-gen.run.xml` `ruoyi-job.run.xml` `ruoyi-monitor.run.xml` `ruoyi-nacos.run.xml` `ruoyi-resource.run.xml` `ruoyi-seata-server.run.xml` `ruoyi-snailai-server.run.xml` `ruoyi-snailjob-server.run.xml` `ruoyi-system.run.xml` `ruoyi-workflow.run.xml` |
| `script/` | 基础设施、配置中心、数据脚本和工作流样例。 | — |
| `script/config/` | 集中保存需要发布或导入外部组件的配置。 | — |
| `script/config/grafana/` | 可导入 Grafana 的 Nacos、JVM、Spring Boot 指标仪表板 JSON。 | `Nacos.json` `README.md` `SLS JVM监控大盘.json` `Spring Boot 3.x Statistics.json` |
| `script/config/nacos/` | Nacos 的 Data ID 模板。公共参数、数据源、服务专用配置及 Seata 服务端属性在此维护。 | `README.md` `application-common.yml` `datasource.yml` `ruoyi-ai.yml` `ruoyi-auth.yml` `ruoyi-gateway.yml` `ruoyi-gen.yml` `ruoyi-job.yml` `ruoyi-monitor.yml` `ruoyi-resource.yml` `ruoyi-snailai-server.yml` `ruoyi-snailjob-server.yml` `ruoyi-system.yml` `ruoyi-workflow.yml` `seata-server.properties` |
| `script/demo/` | 11 份可用于工作流演示的 JSON，涵盖请假、网关、消息事件、定时启动和服务任务。 | `demo_event_cooldown.json` `demo_event_daily_check.json` `demo_event_notify.json` `demo_event_pay_fail.json` `demo_event_refund.json` `demo_event_risk_wait.json` `demo_gateway_classic.json` `demo_gateway_mimic.json` `demo_leave1.json` `demo_service_task.json` `demo_timer_start.json` |
| `script/docker/` | docker-compose.yml 给出全套服务，database.yml 另列 Oracle 和两套 PostgreSQL 示例。子目录放镜像、配置与卷占位说明。 | `database.yml` `docker-compose.yml` |
| `script/docker/elk/` | ELK 日志检索、采集与可视化配置。 | — |
| `script/docker/elk/elasticsearch/` | 搜索服务挂载的索引、日志和插件目录。 | — |
| `script/docker/elk/elasticsearch/data/` | Elasticsearch 数据卷位置说明，不含业务索引快照。 | `README.md` |
| `script/docker/elk/elasticsearch/logs/` | Elasticsearch 运行日志目录占位。 | `README.md` |
| `script/docker/elk/elasticsearch/plugins/` | 扩展插件目录占位，额外插件需另行准备。 | `README.md` |
| `script/docker/elk/kibana/` | Kibana 日志和搜索可视化组件。 | — |
| `script/docker/elk/kibana/config/` | Kibana 服务与 Elasticsearch 连接参数。 | `kibana.yml` |
| `script/docker/elk/logstash/` | Logstash 日志采集组件。 | — |
| `script/docker/elk/logstash/config/` | Logstash 进程级配置。 | `logstash.yml` |
| `script/docker/elk/logstash/pipeline/` | 日志输入、过滤、输出管道定义。 | `logstash.conf` |
| `script/docker/grafana/` | Grafana 服务配置及部署说明，面板 JSON 另见 script/config/grafana。 | `README.md` `grafana.ini` |
| `script/docker/kafka/` | Kafka 消息服务的挂载目录。 | — |
| `script/docker/kafka/data/` | Kafka 数据目录占位。 | `README.md` |
| `script/docker/nacos/` | Nacos 容器部署相关文件。 | — |
| `script/docker/nacos/conf/` | Nacos 服务端进程属性，与应用读取的各个 Data ID 分开。 | `application.properties` |
| `script/docker/nginx/` | 静态站点与反向代理配置。 | — |
| `script/docker/nginx/conf/` | SPA 回退、后端代理、长连接缓冲及 AI 管理入口。 | `nginx.conf` |
| `script/docker/prometheus/` | Prometheus 指标抓取与服务发现配置。 | `prometheus.yml` |
| `script/docker/rabbitmq/` | RabbitMQ 自定义镜像构建文件，带延时交换机插件。 | `Dockerfile` `rabbitmq_delayed_message_exchange-3.13.0.ez` |
| `script/docker/rabbitmq/data/` | RabbitMQ 数据卷目录占位。 | `README.md` |
| `script/docker/rabbitmq/log/` | RabbitMQ 日志卷目录占位。 | `README.md` |
| `script/docker/redis/` | Redis 的配置与数据挂载说明。 | — |
| `script/docker/redis/conf/` | Redis 服务端的持久化、网络等运行参数。 | `redis.conf` |
| `script/docker/redis/data/` | Redis 数据目录占位。本地 Compose 改用命名卷。 | `README.md` |
| `script/docker/rocketmq/` | RocketMQ 的 NameServer 和 Broker 示例。 | — |
| `script/docker/rocketmq/broker1/` | 第一个 Broker 实例的挂载结构。 | — |
| `script/docker/rocketmq/broker1/conf/` | Broker 角色、网络、存储等运行配置。 | `broker.conf` |
| `script/docker/rocketmq/broker1/logs/` | Broker 日志目录占位。 | `README.md` |
| `script/docker/rocketmq/broker1/store/` | 消息存储卷目录占位。 | `README.md` |
| `script/docker/rocketmq/namesrv/` | RocketMQ 路由注册服务的挂载结构。 | — |
| `script/docker/rocketmq/namesrv/logs/` | NameServer 日志目录占位。 | `README.md` |
| `script/docker/seata/` | Seata Server 容器相关文件。 | — |
| `script/docker/seata/conf/` | 事务协调器的注册、配置、存储与运行参数。 | `application.yml` |
| `script/docker/shardingproxy/` | ShardingSphere-Proxy 数据库代理示例。 | — |
| `script/docker/shardingproxy/conf/` | 分片、读写分离、加密、脱敏、影子库及代理服务器配置示例。 | `config-encrypt.yaml` `config-mask.yaml` `config-readwrite-splitting.yaml` `config-shadow.yaml` `config-sharding.yaml` `server.yaml` |
| `script/docker/shardingproxy/ext-lib/` | 代理扩展类路径中的 MySQL JDBC 驱动。 | `mysql-connector-j-8.0.33.jar` |
| `script/docker/skywalking/` | 链路追踪相关挂载说明。 | — |
| `script/docker/skywalking/agent/` | Java Agent 放置说明，本目录跟踪 README。 | `README.md` |
| `script/sql/` | MySQL 的 ry-cloud、ry-workflow、ry-job、ry-ai 四套初始化脚本及其他方言和增量脚本。 | `ry-ai.sql` `ry-cloud.sql` `ry-job.sql` `ry-workflow.sql` |
| `script/sql/oracle/` | Oracle 方言的 cloud、job、workflow 三套脚本。当前目录没有 AI 初始化脚本。 | `oracle_ry_cloud.sql` `oracle_ry_job.sql` `oracle_ry_workflow.sql` |
| `script/sql/postgres/` | PostgreSQL 方言的 cloud、job、workflow、ai 初始化脚本。 | `postgres_ry_ai.sql` `postgres_ry_cloud.sql` `postgres_ry_job.sql` `postgres_ry_workflow.sql` |
| `script/sql/update/` | 已有环境从 6.0.0 升级至 6.1.0 的增量 SQL。 | `update_6.0.0-6.1.0.sql` |

#### ruoyi-api　服务契约

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-api/` | 服务契约。3 组 Dubbo 接口与传输对象，加 1 个版本清单。调用双方共享接口，服务实现保留在业务模块。 | `pom.xml` |
| `ruoyi-api/ruoyi-api-resource/src/` | 资源远程接口的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-api/ruoyi-api-system/src/` | 系统远程接口的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-api/ruoyi-api-workflow/src/` | 工作流远程接口的源码根，隔离主程序与测试代码。 | — |

#### ruoyi-api-bom　契约版本清单

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-api/ruoyi-api-bom/` | 契约版本清单。在 dependencyManagement 中统一三组接口工件的版本，无业务实现。 | `pom.xml` |

#### ruoyi-api-resource　资源远程接口

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-api/ruoyi-api-resource/` | 资源远程接口。声明文件查询、消息推送、邮件和短信能力。RemoteFileServiceMock 提供降级值，RemoteMessageServiceStub 对远程推送异常记日志。 | `pom.xml` |
| `ruoyi-api/ruoyi-api-resource/src/main/` | 资源远程接口的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-api/ruoyi-api-resource/src/main/java/` | 资源远程接口的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-api/ruoyi-api-resource/src/main/java/org/` | 资源远程接口的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-api/ruoyi-api-resource/src/main/java/org/dromara/` | 资源远程接口的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-api/ruoyi-api-resource/src/main/java/org/dromara/resource/` | 资源远程接口的顶层包。声明文件查询、消息推送、邮件和短信能力。RemoteFileServiceMock 提供降级值，RemoteMessageServiceStub 对远程推送异常记日志。 | — |
| `ruoyi-api/ruoyi-api-resource/src/main/java/org/dromara/resource/api/` | 资源远程接口 · 声明远程服务接口、可选降级或代理类，供 Dubbo 消费方和实现方共享。 | `RemoteFileService.java` `RemoteFileServiceMock.java` `RemoteMailService.java` `RemoteMessageService.java` `RemoteMessageServiceStub.java` `RemoteSmsService.java` |
| `ruoyi-api/ruoyi-api-resource/src/main/java/org/dromara/resource/api/domain/` | 资源远程接口 · 服务间传输的数据模型。 | `RemoteFile.java` `RemotePushPayLoad.java` `RemoteSms.java` |

#### ruoyi-api-system　系统远程接口

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-api/ruoyi-api-system/` | 系统远程接口。声明用户、客户端、权限、角色、岗位、部门、字典、配置、日志、数据范围、社交和审批人查询等契约，共享 LoginUser 与传输对象。 | `pom.xml` |
| `ruoyi-api/ruoyi-api-system/src/main/` | 系统远程接口的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-api/ruoyi-api-system/src/main/java/` | 系统远程接口的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-api/ruoyi-api-system/src/main/java/org/` | 系统远程接口的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-api/ruoyi-api-system/src/main/java/org/dromara/` | 系统远程接口的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-api/ruoyi-api-system/src/main/java/org/dromara/system/` | 系统远程接口的顶层包。声明用户、客户端、权限、角色、岗位、部门、字典、配置、日志、数据范围、社交和审批人查询等契约，共享 LoginUser 与传输对象。 | — |
| `ruoyi-api/ruoyi-api-system/src/main/java/org/dromara/system/api/` | 系统远程接口 · 声明远程服务接口、可选降级或代理类，供 Dubbo 消费方和实现方共享。 | `RemoteClientService.java` `RemoteConfigService.java` `RemoteDataScopeService.java` `RemoteDeptService.java` `RemoteDictService.java` `RemoteLogService.java` `RemotePermissionService.java` `RemotePostService.java` `RemoteRoleService.java` `RemoteSocialService.java` `RemoteTaskAssigneeService.java` `RemoteUserService.java` |
| `ruoyi-api/ruoyi-api-system/src/main/java/org/dromara/system/api/domain/` | 系统远程接口 · 服务间传输的数据模型。 | `SysUserOnline.java` |
| `ruoyi-api/ruoyi-api-system/src/main/java/org/dromara/system/api/domain/bo/` | 系统远程接口 · 远程调用的写入、查询与事件参数。 | `RemoteLoginInfoBo.java` `RemoteOperLogBo.java` `RemoteSocialBo.java` `RemoteTaskAssigneeBo.java` `RemoteUserBo.java` |
| `ruoyi-api/ruoyi-api-system/src/main/java/org/dromara/system/api/domain/vo/` | 系统远程接口 · 远程调用返回的只读视图。 | `RemoteClientVo.java` `RemoteDeptVo.java` `RemoteDictDataVo.java` `RemoteDictTypeVo.java` `RemoteSocialVo.java` `RemoteTaskAssigneeVo.java` `RemoteUserVo.java` |
| `ruoyi-api/ruoyi-api-system/src/main/java/org/dromara/system/api/model/` | 系统远程接口 · 跨服务复用的登录用户、角色、岗位及小程序会话模型。 | `LoginUser.java` `PostDTO.java` `RoleDTO.java` `XcxLoginUser.java` |

#### ruoyi-api-workflow　工作流远程接口

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-api/ruoyi-api-workflow/` | 工作流远程接口。声明流程启动、办理、状态、变量和事件操作，提供 Mock、远程 DTO 与流程事件定义。 | `pom.xml` |
| `ruoyi-api/ruoyi-api-workflow/src/main/` | 工作流远程接口的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-api/ruoyi-api-workflow/src/main/java/` | 工作流远程接口的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-api/ruoyi-api-workflow/src/main/java/org/` | 工作流远程接口的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-api/ruoyi-api-workflow/src/main/java/org/dromara/` | 工作流远程接口的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-api/ruoyi-api-workflow/src/main/java/org/dromara/workflow/` | 工作流远程接口的顶层包。声明流程启动、办理、状态、变量和事件操作，提供 Mock、远程 DTO 与流程事件定义。 | — |
| `ruoyi-api/ruoyi-api-workflow/src/main/java/org/dromara/workflow/api/` | 工作流远程接口 · 声明远程服务接口、可选降级或代理类，供 Dubbo 消费方和实现方共享。 | `RemoteWorkflowService.java` `RemoteWorkflowServiceMock.java` |
| `ruoyi-api/ruoyi-api-workflow/src/main/java/org/dromara/workflow/api/domain/` | 工作流远程接口 · 服务间传输的数据模型。 | `RemoteCompleteTask.java` `RemoteFlowCopy.java` `RemoteFlowInstanceBizExt.java` `RemoteStartProcess.java` `RemoteStartProcessReturn.java` `StartMessageEventDTO.java` `StartTimerEventDTO.java` `TriggerMessageEventDTO.java` |
| `ruoyi-api/ruoyi-api-workflow/src/main/java/org/dromara/workflow/api/event/` | 工作流远程接口 · 流程状态、待办任务、删除的跨模块事件结构。 | `ProcessDeleteEvent.java` `ProcessEvent.java` `ProcessTaskEvent.java` |

#### ruoyi-auth　登录认证

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-auth/` | 登录认证。处理验证码、登录、注册、退出和第三方绑定。通过 grantType 选择密码、短信、邮箱、社交或小程序策略，借助 Dubbo 取用户和客户端信息，再由 Sa-Token 建立会话。 | `Dockerfile` `pom.xml` |
| `ruoyi-auth/src/` | 登录认证的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-auth/src/main/` | 登录认证的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-auth/src/main/java/` | 登录认证的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-auth/src/main/java/org/` | 登录认证的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-auth/src/main/java/org/dromara/` | 登录认证的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-auth/src/main/java/org/dromara/auth/` | 登录认证的顶层包。从 RuoYiAuthApplication.java 启动，子包按职责划分。 | `RuoYiAuthApplication.java` |
| `ruoyi-auth/src/main/java/org/dromara/auth/config/` | 生成验证码图片，含波纹与圆形干扰实现。 | `CaptchaConfig.java` `WaveAndCircleCaptcha.java` |
| `ruoyi-auth/src/main/java/org/dromara/auth/controller/` | 登录认证 HTTP 入口，对应 2 个控制器。验证码见 CaptchaController，登录、绑定和登出见 TokenController。 | `CaptchaController.java` `TokenController.java` |
| `ruoyi-auth/src/main/java/org/dromara/auth/domain/` | 登录认证 · 数据库映射实体或本模块领域对象。 | — |
| `ruoyi-auth/src/main/java/org/dromara/auth/domain/vo/` | 登录认证 · 面向接口的响应视图、展示字段及导入导出结构。 | `CaptchaVo.java` `LoginVo.java` |
| `ruoyi-auth/src/main/java/org/dromara/auth/event/` | 定义登录成功后供监听器处理的事件。 | `UserLoginSuccessEvent.java` |
| `ruoyi-auth/src/main/java/org/dromara/auth/form/` | 登录认证 · 密码、邮件、短信、第三方、小程序认证和注册的输入模型。 | `EmailLoginBody.java` `PasswordLoginBody.java` `RegisterBody.java` `SmsLoginBody.java` `SocialLoginBody.java` `XcxLoginBody.java` |
| `ruoyi-auth/src/main/java/org/dromara/auth/listener/` | 接收用户行为和登录成功事件，处理登录后续动作。 | `UserActionListener.java` `UserLoginSuccessListener.java` |
| `ruoyi-auth/src/main/java/org/dromara/auth/properties/` | 登录认证 · 外部参数、开关和超时等配置的绑定对象。 | `CaptchaProperties.java` `UserPasswordProperties.java` |
| `ruoyi-auth/src/main/java/org/dromara/auth/service/` | 认证策略路由、登录检查、注册和登出逻辑。 | `IAuthStrategy.java` `SysLoginService.java` |
| `ruoyi-auth/src/main/java/org/dromara/auth/service/impl/` | 按登录类型区分密码、邮箱、短信、第三方和小程序策略。 | `EmailAuthStrategy.java` `PasswordAuthStrategy.java` `SmsAuthStrategy.java` `SocialAuthStrategy.java` `XcxAuthStrategy.java` |
| `ruoyi-auth/src/main/resources/` | 登录认证的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-plus.xml` |

#### ruoyi-common　公共能力

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/` | 公共能力。35 个子项目，含 2 个 BOM 和 33 个 JAR。通过依赖、自动配置、SPI 或资源文件提供能力。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-ai/src/` | 智能体接入的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-bus/src/` | 分布式事件的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-core/src/` | 基础模型与工具的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-doc/src/` | 接口文档的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/` | 服务间 RPC的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/` | 搜索引擎接入的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/` | 接口与字段加密的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-excel/src/` | 表格进出的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-job/src/` | 调度客户端的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-json/src/` | JSON 序列化的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/` | 服务内步骤编排的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/` | 自定义选址的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-log/src/` | 业务操作审计的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-logstash/src/` | 集中采集的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-mail/src/` | 邮件发送的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/` | MCP 客户端与服务端的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/` | 设备消息接入的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/` | 数据库访问的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-oss/src/` | 对象存储客户端的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-prometheus/src/` | 运行指标的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-push/src/` | 客户端实时推送的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-redis/src/` | 共享缓存与并发的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/` | 会话与授权数据的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-seata/src/` | 分布式事务接入的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-security/src/` | 服务侧访问校验的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/` | 输出脱敏的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/` | 基础服务适配的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-skylog/src/` | 链路日志的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-sms/src/` | 短信发送的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-social/src/` | 第三方登录的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-translation/src/` | 字段翻译的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-common/ruoyi-common-web/src/` | Web 公共处理的源码根，隔离主程序与测试代码。 | — |

#### ruoyi-common-ai　智能体接入

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-ai/` | 智能体接入。封装 Snail AI 聊天、执行器与 OpenAPI starter 的启用条件。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-ai/src/main/` | 智能体接入的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-ai/src/main/java/` | 智能体接入的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-ai/src/main/java/org/` | 智能体接入的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-ai/src/main/java/org/dromara/` | 智能体接入的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-ai/src/main/java/org/dromara/common/` | 智能体接入所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-ai/src/main/java/org/dromara/common/ai/` | 智能体接入的顶层包。封装 Snail AI 聊天、执行器与 OpenAPI starter 的启用条件。 | — |
| `ruoyi-common/ruoyi-common-ai/src/main/java/org/dromara/common/ai/config/` | 智能体接入的配置入口。封装 Snail AI 聊天、执行器与 OpenAPI starter 的启用条件。 | `SnailAiConfig.java` |
| `ruoyi-common/ruoyi-common-ai/src/main/resources/` | 智能体接入的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-ai/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-ai/src/main/resources/META-INF/spring/` | 智能体接入的自动配置候选类为 SnailAiConfig。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-ai/src/test/` | 智能体接入的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-ai/src/test/java/` | 智能体接入的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-ai/src/test/java/org/` | 智能体接入测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-ai/src/test/java/org/dromara/` | 智能体接入测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-ai/src/test/java/org/dromara/common/` | 智能体接入测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-ai/src/test/java/org/dromara/common/ai/` | 智能体接入测试包 org.dromara.common.ai。测试主题包括 SnailAiConfig。 | `SnailAiConfigTest.java` |

#### ruoyi-common-alibaba-bom　云组件版本

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-alibaba-bom/` | 云组件版本。管理 Spring Cloud Alibaba、Nacos Client、Dubbo、Seata 及扩展版本，供根 POM 导入。 | `pom.xml` |

#### ruoyi-common-bom　公共依赖版本

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-bom/` | 公共依赖版本。以 dependencyManagement 统一公共模块及相关工件版本。版本管理本身不会将每个依赖装入服务。 | `pom.xml` |

#### ruoyi-common-bus　分布式事件

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-bus/` | 分布式事件。在没有其他 Stream Binder 等条件满足时，配置基于 Redis Stream 的 Spring Cloud Bus 绑定器，包含消费组、确认、重试与死信处理。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-bus/src/main/` | 分布式事件的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-bus/src/main/java/` | 分布式事件的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-bus/src/main/java/org/` | 分布式事件的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-bus/src/main/java/org/dromara/` | 分布式事件的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-bus/src/main/java/org/dromara/common/` | 分布式事件所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-bus/src/main/java/org/dromara/common/bus/` | 分布式事件的顶层包。在没有其他 Stream Binder 等条件满足时，配置基于 Redis Stream 的 Spring Cloud Bus 绑定器，包含消费组、确认、重试与死信处理。 | — |
| `ruoyi-common/ruoyi-common-bus/src/main/java/org/dromara/common/bus/config/` | 分布式事件的配置入口。在没有其他 Stream Binder 等条件满足时，配置基于 Redis Stream 的 Spring Cloud Bus 绑定器，包含消费组、确认、重试与死信处理。 | `BusCustomConfiguration.java` `NoExternalStreamBinderCondition.java` `RedisBusBinderConfiguration.java` `RedisBusProperties.java` |
| `ruoyi-common/ruoyi-common-bus/src/main/java/org/dromara/common/bus/redis/` | 分布式事件 · 基于 Redis Stream 的消息绑定器和健康检查。 | `RedisBusHealthIndicator.java` `RedisMessageChannelBinder.java` |
| `ruoyi-common/ruoyi-common-bus/src/main/resources/` | 分布式事件的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-bus/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-bus/src/main/resources/META-INF/spring/` | 分布式事件的自动配置候选类为 BusCustomConfiguration、RedisBusBinderConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-bus/src/test/` | 分布式事件的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-bus/src/test/java/` | 分布式事件的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-bus/src/test/java/org/` | 分布式事件测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-bus/src/test/java/org/dromara/` | 分布式事件测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-bus/src/test/java/org/dromara/common/` | 分布式事件测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-bus/src/test/java/org/dromara/common/bus/` | 分布式事件测试包 org.dromara.common.bus。测试主题包括 BusFunction。 | `BusFunctionTest.java` |

#### ruoyi-common-core　基础模型与工具

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-core/` | 基础模型与工具。统一返回 R、分页 PageResult、异常、常量、校验分组、线程池、对象转换、树结构和基础服务接口。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-core/src/main/` | 基础模型与工具的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-core/src/main/java/` | 基础模型与工具的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/` | 基础模型与工具的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/` | 基础模型与工具的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/` | 基础模型与工具所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/` | 基础模型与工具的顶层包。统一返回 R、分页 PageResult、异常、常量、校验分组、线程池、对象转换、树结构和基础服务接口。 | — |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/config/` | 基础模型与工具的配置入口。统一返回 R、分页 PageResult、异常、常量、校验分组、线程池、对象转换、树结构和基础服务接口。 | `ApplicationConfig.java` `ThreadPoolConfig.java` `ValidatorConfig.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/constant/` | 基础模型与工具 · 共享常量、缓存键或约定标识。 | `CacheNames.java` `Constants.java` `GlobalConstants.java` `HttpStatus.java` `RegexConstants.java` `SystemConstants.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/domain/` | 统一接口响应 R 和分页返回 PageResult。 | `PageResult.java` `R.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/domain/model/` | 基础模型与工具 · 登录请求公共基类，供不同授权类型继承。 | `LoginBody.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/enums/` | 基础模型与工具 · 约束状态、策略和类型的取值。 | `BusinessStatusEnum.java` `DeviceType.java` `FormatsType.java` `LoginType.java` `PushSourceEnum.java` `PushTypeEnum.java` `UserStatus.java` `UserType.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/exception/` | 基础模型与工具 · 业务异常类型和分类。 | `ServiceException.java` `SseException.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/exception/base/` | 基础模型与工具 · 公共异常基类。 | `BaseException.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/exception/file/` | 基础模型与工具 · 文件大小、名称长度等上传异常。 | `FileException.java` `FileNameLengthLimitExceededException.java` `FileSizeLimitExceededException.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/exception/user/` | 基础模型与工具 · 账户、验证码和验证码过期异常。 | `CaptchaException.java` `CaptchaExpireException.java` `UserException.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/factory/` | 基础模型与工具 · 按参数或配置创建、复用组件实例。 | `RegexPatternPoolFactory.java` `YmlPropertySourceFactory.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/service/` | 抽象字典和权限查询，具体远程适配见 ruoyi-common-service-impl。 | `DictService.java` `PermissionService.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/utils/` | 基础模型与工具 · 本模块提供给调用方的操作工具。 | `DateUtils.java` `DesensitizedUtils.java` `MapstructUtils.java` `MessageUtils.java` `NetUtils.java` `ObjectUtils.java` `ServletUtils.java` `SpringUtils.java` `StreamUtils.java` `StringUtils.java` `ThreadUtils.java` `TreeBuildUtils.java` `ValidatorUtils.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/utils/file/` | 基础模型与工具 · 文件操作与 MIME 类型判断。 | `FileUtils.java` `MimeTypeUtils.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/utils/ip/` | 基础模型与工具 · IP 地址与离线归属地解析。 | `AddressUtils.java` `RegionUtils.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/utils/reflect/` | 基础模型与工具 · 反射和注解访问。 | `AnnotationUtils.java` `ReflectUtils.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/utils/regex/` | 基础模型与工具 · 正则匹配与格式校验。 | `RegexUtils.java` `RegexValidator.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/utils/sql/` | 基础模型与工具 · SQL 参数及排序片段检查。 | `SqlUtil.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/validate/` | 基础模型与工具 · 校验分组或自定义校验器。 | `AddGroup.java` `EditGroup.java` `QueryGroup.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/validate/dicts/` | 基础模型与工具 · 按字典可选值验证输入。 | `DictPattern.java` `DictPatternValidator.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/validate/enums/` | 基础模型与工具 · 按枚举可选值验证输入。 | `EnumPattern.java` `EnumPatternValidator.java` |
| `ruoyi-common/ruoyi-common-core/src/main/java/org/dromara/common/core/xss/` | 基础模型与工具 · 输入内容的 XSS 校验注解及实现。 | `Xss.java` `XssValidator.java` |
| `ruoyi-common/ruoyi-common-core/src/main/resources/` | 基础模型与工具的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-core/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-core/src/main/resources/META-INF/spring/` | 基础模型与工具的自动配置候选类为 SpringUtils、ApplicationConfig、ValidatorConfig、ThreadPoolConfig。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-core/src/main/resources/i18n/` | 默认、英文及中文的消息文本与错误提示。 | `messages.properties` `messages_en_US.properties` `messages_zh_CN.properties` |
| `ruoyi-common/ruoyi-common-core/src/test/` | 基础模型与工具的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-core/src/test/java/` | 基础模型与工具的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/` | 基础模型与工具测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/dromara/` | 基础模型与工具测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/dromara/common/` | 基础模型与工具测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/dromara/common/core/` | 基础模型与工具测试包 org.dromara.common.core。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/dromara/common/core/domain/` | 基础模型与工具测试包 org.dromara.common.core.domain。测试主题包括 ResponseModel。 | `ResponseModelTest.java` |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/dromara/common/core/enums/` | 基础模型与工具测试包 org.dromara.common.core.enums。测试主题包括 BusinessStatusEnum。 | `BusinessStatusEnumTest.java` |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/dromara/common/core/factory/` | 基础模型与工具测试包 org.dromara.common.core.factory。测试主题包括 YmlPropertySourceFactory。 | `YmlPropertySourceFactoryTest.java` |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/dromara/common/core/utils/` | 基础模型与工具测试包 org.dromara.common.core.utils。测试主题包括 CoreFrameworkUtilityContract、CoreInfrastructureContract、CoreUtilityBoundary、DateNetDesensitizedUtils、SqlUtil、StreamUtils、StringUtils、TreeBuildUtils。 | `CoreFrameworkUtilityContractTest.java` `CoreInfrastructureContractTest.java` `CoreUtilityBoundaryTest.java` `DateNetDesensitizedUtilsTest.java` `SqlUtilTest.java` `StreamUtilsTest.java` `StringUtilsTest.java` `TreeBuildUtilsTest.java` |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/dromara/common/core/validate/` | 基础模型与工具测试包 org.dromara.common.core.validate。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-core/src/test/java/org/dromara/common/core/validate/enums/` | 基础模型与工具测试包 org.dromara.common.core.validate.enums。测试主题包括 EnumPatternValidator。 | `EnumPatternValidatorTest.java` |

#### ruoyi-common-doc　接口文档

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-doc/` | 接口文档。对接 SpringDoc，读取 JavaDoc 与 Sa-Token 注解元数据，定制接口标签和操作说明。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-doc/src/main/` | 接口文档的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-doc/src/main/java/` | 接口文档的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/` | 接口文档的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/dromara/` | 接口文档的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/dromara/common/` | 接口文档所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/dromara/common/doc/` | 接口文档的顶层包。对接 SpringDoc，读取 JavaDoc 与 Sa-Token 注解元数据，定制接口标签和操作说明。 | — |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/dromara/common/doc/config/` | 接口文档的配置入口。对接 SpringDoc，读取 JavaDoc 与 Sa-Token 注解元数据，定制接口标签和操作说明。 | `PlusPaths.java` `SpringDocAutoConfiguration.java` |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/dromara/common/doc/config/properties/` | 接口文档 · 将外部配置绑定为有类型的属性对象。 | `SpringDocProperties.java` |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/dromara/common/doc/core/` | 接口文档 · 本模块主要接口和实现，供上层配置或业务代码使用。 | — |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/dromara/common/doc/core/customizer/` | 接口文档 · 生成 OpenAPI 操作和类标签时补充说明。 | `ClassTagOperationCustomizer.java` `JavadocOperationCustomizer.java` |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/dromara/common/doc/core/model/` | 接口文档 · 记录 Sa-Token 安全元数据。 | `SaTokenSecurityMetadata.java` |
| `ruoyi-common/ruoyi-common-doc/src/main/java/org/dromara/common/doc/core/resolver/` | 接口文档 · 解析接口的 JavaDoc 和权限元数据。 | `AbstractMetadataJavadocResolver.java` `JavadocResolver.java` `SaTokenAnnotationMetadataJavadocResolver.java` |
| `ruoyi-common/ruoyi-common-doc/src/main/resources/` | 接口文档的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-doc/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-doc/src/main/resources/META-INF/spring/` | 接口文档的自动配置候选类为 SpringDocAutoConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-doc/src/test/` | 接口文档的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-doc/src/test/java/` | 接口文档的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-doc/src/test/java/org/` | 接口文档测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-doc/src/test/java/org/dromara/` | 接口文档测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-doc/src/test/java/org/dromara/common/` | 接口文档测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-doc/src/test/java/org/dromara/common/doc/` | 接口文档测试包 org.dromara.common.doc。测试主题包括 SaTokenSecurityMetadata。 | `SaTokenSecurityMetadataTest.java` |

#### ruoyi-common-dubbo　服务间 RPC

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-dubbo/` | 服务间 RPC。提供请求过滤、异常处理、注册中心及元数据配置。通过 Dubbo SPI 接入基于 Redisson 的元数据上报。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/` | 服务间 RPC的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/` | 服务间 RPC的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/` | 服务间 RPC的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/apache/` | Dubbo 的 Redisson 元数据上报工厂及实现。项目中的适配代码使用第三方包路径 org.apache。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/apache/dubbo/` | Dubbo 的 Redisson 元数据上报工厂及实现。项目中的适配代码使用第三方包路径 org.apache.dubbo。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/apache/dubbo/metadata/` | Dubbo 的 Redisson 元数据上报工厂及实现。项目中的适配代码使用第三方包路径 org.apache.dubbo.metadata。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/apache/dubbo/metadata/store/` | Dubbo 的 Redisson 元数据上报工厂及实现。项目中的适配代码使用第三方包路径 org.apache.dubbo.metadata.store。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/apache/dubbo/metadata/store/redis/` | Dubbo 的 Redisson 元数据上报工厂及实现。项目中的适配代码使用第三方包路径 org.apache.dubbo.metadata.store.redis。 | `RedissonMetadataReport.java` `RedissonMetadataReportFactory.java` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/dromara/` | 服务间 RPC的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/dromara/common/` | 服务间 RPC所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/dromara/common/dubbo/` | 服务间 RPC的顶层包。提供请求过滤、异常处理、注册中心及元数据配置。通过 Dubbo SPI 接入基于 Redisson 的元数据上报。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/dromara/common/dubbo/config/` | 服务间 RPC的配置入口。提供请求过滤、异常处理、注册中心及元数据配置。通过 Dubbo SPI 接入基于 Redisson 的元数据上报。 | `CustomBeanFactoryPostProcessor.java` `DubboConfiguration.java` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/dromara/common/dubbo/enumd/` | 服务间 RPC · Dubbo 请求日志相关枚举，目录拼写为 enumd。 | `RequestLogEnum.java` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/dromara/common/dubbo/filter/` | 记录 Dubbo 调用的请求信息和耗时。 | `DubboRequestFilter.java` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/dromara/common/dubbo/handler/` | 服务间 RPC · 处理请求、框架回调或异常。 | `DubboExceptionHandler.java` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/java/org/dromara/common/dubbo/properties/` | 服务间 RPC · 外部参数、开关和超时等配置的绑定对象。 | `DubboCustomProperties.java` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/resources/` | 服务间 RPC的类路径资源，打入公共 JAR。 | `common-dubbo.yml` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/main/resources/META-INF/dubbo/` | Dubbo 扩展点映射，例如过滤器或负载均衡实现。 | `org.apache.dubbo.rpc.Filter` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/resources/META-INF/dubbo/internal/` | 注册 Redis 元数据上报工厂。 | `org.apache.dubbo.metadata.report.MetadataReportFactory` |
| `ruoyi-common/ruoyi-common-dubbo/src/main/resources/META-INF/spring/` | 服务间 RPC的自动配置候选类为 DubboConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-dubbo/src/test/` | 服务间 RPC的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/test/java/` | 服务间 RPC的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/test/java/org/` | 服务间 RPC测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/test/java/org/dromara/` | 服务间 RPC测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/test/java/org/dromara/common/` | 服务间 RPC测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-dubbo/src/test/java/org/dromara/common/dubbo/` | 服务间 RPC测试包 org.dromara.common.dubbo。测试主题包括 DubboFunction。 | `DubboFunctionTest.java` |

#### ruoyi-common-elasticsearch　搜索引擎接入

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-elasticsearch/` | 搜索引擎接入。引入 Easy-ES 自动配置和环境处理器。文档模型、Mapper 及操作示例在 demo 中。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/` | 搜索引擎接入的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/java/` | 搜索引擎接入的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/java/org/` | 搜索引擎接入的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/java/org/dromara/` | 搜索引擎接入的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/java/org/dromara/common/` | 搜索引擎接入所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/java/org/dromara/common/elasticsearch/` | 搜索引擎接入的顶层包。引入 Easy-ES 自动配置和环境处理器。文档模型、Mapper 及操作示例在 demo 中。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/java/org/dromara/common/elasticsearch/config/` | 搜索引擎接入的配置入口。引入 Easy-ES 自动配置和环境处理器。文档模型、Mapper 及操作示例在 demo 中。 | `ActuatorEnvironmentPostProcessor.java` `EasyEsConfiguration.java` |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/resources/` | 搜索引擎接入的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | `spring.factories` |
| `ruoyi-common/ruoyi-common-elasticsearch/src/main/resources/META-INF/spring/` | 搜索引擎接入的自动配置候选类为 EasyEsConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-elasticsearch/src/test/` | 搜索引擎接入的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/test/java/` | 搜索引擎接入的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/test/java/org/` | 搜索引擎接入测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/test/java/org/dromara/` | 搜索引擎接入测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/test/java/org/dromara/common/` | 搜索引擎接入测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-elasticsearch/src/test/java/org/dromara/common/elasticsearch/` | 搜索引擎接入测试包 org.dromara.common.elasticsearch。测试主题包括 ActuatorEnvironmentPostProcessor。 | `ActuatorEnvironmentPostProcessorTest.java` |

#### ruoyi-common-encrypt　接口与字段加密

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-encrypt/` | 接口与字段加密。区分接口请求响应加解密与 MyBatis 字段处理，分别由注解、配置、过滤器和拦截器参与。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/` | 接口与字段加密的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/` | 接口与字段加密的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/` | 接口与字段加密的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/` | 接口与字段加密的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/` | 接口与字段加密所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/` | 接口与字段加密的顶层包。区分接口请求响应加解密与 MyBatis 字段处理，分别由注解、配置、过滤器和拦截器参与。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/annotation/` | 接口与字段加密 · 供业务类、方法或字段声明行为的注解。 | `ApiEncrypt.java` `EncryptField.java` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/config/` | 接口与字段加密的配置入口。区分接口请求响应加解密与 MyBatis 字段处理，分别由注解、配置、过滤器和拦截器参与。 | `ApiDecryptAutoConfiguration.java` `EncryptorAutoConfiguration.java` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/core/` | 接口与字段加密 · 本模块主要接口和实现，供上层配置或业务代码使用。 | `EncryptContext.java` `EncryptContextFactory.java` `EncryptedFieldProcessor.java` `EncryptorManager.java` `IEncryptor.java` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/core/encryptor/` | 接口与字段加密 · 各算法的实现与公共基类。 | `AbstractEncryptor.java` `AesEncryptor.java` `Base64Encryptor.java` `RsaEncryptor.java` `Sm2Encryptor.java` `Sm4Encryptor.java` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/enums/` | 接口与字段加密 · 约束状态、策略和类型的取值。 | `AlgorithmType.java` `EncodeType.java` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/filter/` | 接口与字段加密 · 请求、RPC 或消息过滤及上下文处理。 | `CryptoFilter.java` `DecryptRequestBodyWrapper.java` `EncryptResponseBodyWrapper.java` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/interceptor/` | 接口与字段加密 · 在框架拦截点执行附加处理。 | `MybatisDecryptInterceptor.java` `MybatisEncryptInterceptor.java` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/properties/` | 接口与字段加密 · 外部参数、开关和超时等配置的绑定对象。 | `ApiDecryptProperties.java` `EncryptorProperties.java` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/java/org/dromara/common/encrypt/utils/` | 接口与字段加密 · 本模块提供给调用方的操作工具。 | `EncryptUtils.java` |
| `ruoyi-common/ruoyi-common-encrypt/src/main/resources/` | 接口与字段加密的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/main/resources/META-INF/spring/` | 接口与字段加密的自动配置候选类为 EncryptorAutoConfiguration、ApiDecryptAutoConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-encrypt/src/test/` | 接口与字段加密的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/test/java/` | 接口与字段加密的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/test/java/org/` | 接口与字段加密测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/test/java/org/dromara/` | 接口与字段加密测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/test/java/org/dromara/common/` | 接口与字段加密测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-encrypt/src/test/java/org/dromara/common/encrypt/` | 接口与字段加密测试包 org.dromara.common.encrypt。测试主题包括 EncryptFunction、EncryptInfrastructure。 | `EncryptFunctionTest.java` `EncryptInfrastructureTest.java` |

#### ruoyi-common-excel　表格进出

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-excel/` | 表格进出。基于 Fesod 处理读取、写出、监听器、字典与枚举转换、合并单元格、必填标记和下拉选项。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-excel/src/main/` | 表格进出的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-excel/src/main/java/` | 表格进出的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-excel/src/main/java/org/` | 表格进出的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-excel/src/main/java/org/dromara/` | 表格进出的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-excel/src/main/java/org/dromara/common/` | 表格进出所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-excel/src/main/java/org/dromara/common/excel/` | 表格进出的顶层包。基于 Fesod 处理读取、写出、监听器、字典与枚举转换、合并单元格、必填标记和下拉选项。 | — |
| `ruoyi-common/ruoyi-common-excel/src/main/java/org/dromara/common/excel/annotation/` | 表格进出 · 供业务类、方法或字段声明行为的注解。 | `CellMerge.java` `ExcelDictFormat.java` `ExcelDynamicOptions.java` `ExcelEnumFormat.java` `ExcelNotation.java` `ExcelRequired.java` |
| `ruoyi-common/ruoyi-common-excel/src/main/java/org/dromara/common/excel/convert/` | 表格进出 · Excel 字典、枚举与大数单元格转换。 | `ExcelBigNumberConvert.java` `ExcelDictConvert.java` `ExcelEnumConvert.java` |
| `ruoyi-common/ruoyi-common-excel/src/main/java/org/dromara/common/excel/core/` | 表格进出 · 本模块主要接口和实现，供上层配置或业务代码使用。 | `CellMergeHandler.java` `CellMergeStrategy.java` `DefaultExcelListener.java` `DefaultExcelResult.java` `DropDownOptions.java` `ExcelDownHandler.java` `ExcelListener.java` `ExcelOptionsProvider.java` `ExcelResult.java` |
| `ruoyi-common/ruoyi-common-excel/src/main/java/org/dromara/common/excel/handler/` | 表格进出 · 处理请求、框架回调或异常。 | `DataWriteHandler.java` |
| `ruoyi-common/ruoyi-common-excel/src/main/java/org/dromara/common/excel/utils/` | 表格进出 · 本模块提供给调用方的操作工具。 | `ExcelBuilder.java` `ExcelWriterWrapper.java` |
| `ruoyi-common/ruoyi-common-excel/src/test/` | 表格进出的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-excel/src/test/java/` | 表格进出的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-excel/src/test/java/org/` | 表格进出测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-excel/src/test/java/org/dromara/` | 表格进出测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-excel/src/test/java/org/dromara/common/` | 表格进出测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-excel/src/test/java/org/dromara/common/excel/` | 表格进出测试包 org.dromara.common.excel。测试主题包括 ExcelBuilder、ExcelConvert、ExcelFunction、ExcelWriterWrapper。 | `ExcelBuilderTest.java` `ExcelConvertTest.java` `ExcelFunctionTest.java` `ExcelWriterWrapperTest.java` |

#### ruoyi-common-job　调度客户端

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-job/` | 调度客户端。为任务执行器装配 SnailJob 客户端与服务端连接参数。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-job/src/main/` | 调度客户端的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-job/src/main/java/` | 调度客户端的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-job/src/main/java/org/` | 调度客户端的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-job/src/main/java/org/dromara/` | 调度客户端的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-job/src/main/java/org/dromara/common/` | 调度客户端所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-job/src/main/java/org/dromara/common/job/` | 调度客户端的顶层包。为任务执行器装配 SnailJob 客户端与服务端连接参数。 | — |
| `ruoyi-common/ruoyi-common-job/src/main/java/org/dromara/common/job/config/` | 调度客户端的配置入口。为任务执行器装配 SnailJob 客户端与服务端连接参数。 | `SnailJobConfig.java` |
| `ruoyi-common/ruoyi-common-job/src/main/java/org/dromara/common/job/config/properties/` | 调度客户端 · 将外部配置绑定为有类型的属性对象。 | `SnailJobServerProperties.java` |
| `ruoyi-common/ruoyi-common-job/src/main/resources/` | 调度客户端的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-job/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-job/src/main/resources/META-INF/spring/` | 调度客户端的自动配置候选类为 SnailJobConfig。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-job/src/test/` | 调度客户端的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-job/src/test/java/` | 调度客户端的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-job/src/test/java/org/` | 调度客户端测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-job/src/test/java/org/dromara/` | 调度客户端测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-job/src/test/java/org/dromara/common/` | 调度客户端测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-job/src/test/java/org/dromara/common/job/` | 调度客户端测试包 org.dromara.common.job。测试主题包括 SnailJobConfig。 | `SnailJobConfigTest.java` |

#### ruoyi-common-json　JSON 序列化

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-json/` | JSON 序列化。配置 Jackson，处理大数、时间和 JSON 校验。增强组件在返回前收集字段、准备数据、处理值。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-json/src/main/` | JSON 序列化的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-json/src/main/java/` | JSON 序列化的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-json/src/main/java/org/` | JSON 序列化的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-json/src/main/java/org/dromara/` | JSON 序列化的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-json/src/main/java/org/dromara/common/` | JSON 序列化所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-json/src/main/java/org/dromara/common/json/` | JSON 序列化的顶层包。配置 Jackson，处理大数、时间和 JSON 校验。增强组件在返回前收集字段、准备数据、处理值。 | — |
| `ruoyi-common/ruoyi-common-json/src/main/java/org/dromara/common/json/config/` | JSON 序列化的配置入口。配置 Jackson，处理大数、时间和 JSON 校验。增强组件在返回前收集字段、准备数据、处理值。 | `JacksonConfig.java` `JsonEnhancementConfig.java` |
| `ruoyi-common/ruoyi-common-json/src/main/java/org/dromara/common/json/enhance/` | JSON 序列化 · 响应增强上下文和字段收集、准备、处理接口。 | `JsonEnhancementContext.java` `JsonFieldContext.java` `JsonFieldProcessor.java` `JsonValueEnhancer.java` |
| `ruoyi-common/ruoyi-common-json/src/main/java/org/dromara/common/json/handler/` | 大数序列化、日期和时间反序列化。 | `BigNumberSerializer.java` `CustomDateDeserializer.java` `CustomLocalDateTimeDeserializer.java` |
| `ruoyi-common/ruoyi-common-json/src/main/java/org/dromara/common/json/utils/` | JSON 序列化 · 本模块提供给调用方的操作工具。 | `JsonUtils.java` |
| `ruoyi-common/ruoyi-common-json/src/main/java/org/dromara/common/json/validate/` | JSON 序列化 · 校验分组或自定义校验器。 | `JsonPattern.java` `JsonPatternValidator.java` `JsonType.java` |
| `ruoyi-common/ruoyi-common-json/src/main/resources/` | JSON 序列化的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-json/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-json/src/main/resources/META-INF/spring/` | JSON 序列化的自动配置候选类为 JacksonConfig、JsonEnhancementConfig。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-json/src/test/` | JSON 序列化的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-json/src/test/java/` | JSON 序列化的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-json/src/test/java/org/` | JSON 序列化测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-json/src/test/java/org/dromara/` | JSON 序列化测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-json/src/test/java/org/dromara/common/` | JSON 序列化测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-json/src/test/java/org/dromara/common/json/` | JSON 序列化测试包 org.dromara.common.json。下钻到子包查看测试用例。 | `JsonTestContext.java` |
| `ruoyi-common/ruoyi-common-json/src/test/java/org/dromara/common/json/config/` | JSON 序列化测试包 org.dromara.common.json.config。测试主题包括 JacksonConfig。 | `JacksonConfigTest.java` |
| `ruoyi-common/ruoyi-common-json/src/test/java/org/dromara/common/json/enhance/` | JSON 序列化测试包 org.dromara.common.json.enhance。测试主题包括 JsonEnhancementContext、JsonValueEnhancer。 | `JsonEnhancementContextTest.java` `JsonValueEnhancerTest.java` |
| `ruoyi-common/ruoyi-common-json/src/test/java/org/dromara/common/json/utils/` | JSON 序列化测试包 org.dromara.common.json.utils。测试主题包括 JsonUtils。 | `JsonUtilsTest.java` |
| `ruoyi-common/ruoyi-common-json/src/test/java/org/dromara/common/json/validate/` | JSON 序列化测试包 org.dromara.common.json.validate。测试主题包括 JsonPatternValidator。 | `JsonPatternValidatorTest.java` |

#### ruoyi-common-liteflow　服务内步骤编排

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-liteflow/` | 服务内步骤编排。包装 LiteFlow 执行、条件、上下文校验和失败处理。流程业务链定义放在 workflow 的资源目录。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-liteflow/src/main/` | 服务内步骤编排的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/main/java/` | 服务内步骤编排的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/main/java/org/` | 服务内步骤编排的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/main/java/org/dromara/` | 服务内步骤编排的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/main/java/org/dromara/common/` | 服务内步骤编排所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/main/java/org/dromara/common/liteflow/` | 服务内步骤编排的顶层包。包装 LiteFlow 执行、条件、上下文校验和失败处理。流程业务链定义放在 workflow 的资源目录。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/main/java/org/dromara/common/liteflow/component/` | 服务内步骤编排 · LiteFlow 通用节点，涵盖恒真、恒假、失败、空操作与上下文校验。 | `AlwaysFalseComponent.java` `AlwaysTrueComponent.java` `ContextRequiredComponent.java` `FailComponent.java` `NoopComponent.java` |
| `ruoyi-common/ruoyi-common-liteflow/src/main/java/org/dromara/common/liteflow/config/` | 服务内步骤编排的配置入口。包装 LiteFlow 执行、条件、上下文校验和失败处理。流程业务链定义放在 workflow 的资源目录。 | `LiteFlowAutoConfiguration.java` |
| `ruoyi-common/ruoyi-common-liteflow/src/main/java/org/dromara/common/liteflow/core/` | 服务内步骤编排 · 本模块主要接口和实现，供上层配置或业务代码使用。 | `FailMessageProvider.java` |
| `ruoyi-common/ruoyi-common-liteflow/src/main/java/org/dromara/common/liteflow/utils/` | 服务内步骤编排 · 本模块提供给调用方的操作工具。 | `LiteFlowUtils.java` |
| `ruoyi-common/ruoyi-common-liteflow/src/main/resources/` | 服务内步骤编排的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/main/resources/META-INF/spring/` | 服务内步骤编排的自动配置候选类为 LiteFlowAutoConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-liteflow/src/test/` | 服务内步骤编排的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/test/java/` | 服务内步骤编排的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/test/java/org/` | 服务内步骤编排测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/test/java/org/dromara/` | 服务内步骤编排测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/test/java/org/dromara/common/` | 服务内步骤编排测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-liteflow/src/test/java/org/dromara/common/liteflow/` | 服务内步骤编排测试包 org.dromara.common.liteflow。测试主题包括 LiteFlowComponent、LiteFlowUtils。 | `LiteFlowComponentTest.java` `LiteFlowUtilsTest.java` |

#### ruoyi-common-loadbalancer　自定义选址

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-loadbalancer/` | 自定义选址。提供 Spring Cloud 与 Dubbo 的本机优先、随机回退策略。实际采用哪种策略取决于依赖与装配。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/` | 自定义选址的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/java/` | 自定义选址的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/java/org/` | 自定义选址的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/java/org/dromara/` | 自定义选址的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/java/org/dromara/common/` | 自定义选址所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/java/org/dromara/common/loadbalance/` | 自定义选址的顶层包。提供 Spring Cloud 与 Dubbo 的本机优先、随机回退策略。实际采用哪种策略取决于依赖与装配。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/java/org/dromara/common/loadbalance/config/` | 自定义选址的配置入口。提供 Spring Cloud 与 Dubbo 的本机优先、随机回退策略。实际采用哪种策略取决于依赖与装配。 | `CustomEnvironmentPostProcessor.java` `CustomLoadBalanceAutoConfiguration.java` `CustomLoadBalanceClientConfiguration.java` |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/java/org/dromara/common/loadbalance/core/` | 自定义选址 · 本模块主要接口和实现，供上层配置或业务代码使用。 | `CustomDubboLoadBalancer.java` `CustomSpringCloudLoadBalancer.java` |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/resources/` | 自定义选址的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | `spring.factories` |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/resources/META-INF/dubbo/` | Dubbo 扩展点映射，例如过滤器或负载均衡实现。 | `org.apache.dubbo.rpc.cluster.LoadBalance` |
| `ruoyi-common/ruoyi-common-loadbalancer/src/main/resources/META-INF/spring/` | 自定义选址的自动配置候选类为 CustomLoadBalanceAutoConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-loadbalancer/src/test/` | 自定义选址的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/test/java/` | 自定义选址的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/test/java/org/` | 自定义选址测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/test/java/org/dromara/` | 自定义选址测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/test/java/org/dromara/common/` | 自定义选址测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/test/java/org/dromara/common/loadbalance/` | 自定义选址测试包 org.dromara.common.loadbalance。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-loadbalancer/src/test/java/org/dromara/common/loadbalance/core/` | 自定义选址测试包 org.dromara.common.loadbalance.core。测试主题包括 LoadBalanceFunction。 | `LoadBalanceFunctionTest.java` |

#### ruoyi-common-log　业务操作审计

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-log/` | 业务操作审计。用注解、切面、事件与远程日志服务记录业务操作和登录事件。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-log/src/main/` | 业务操作审计的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-log/src/main/java/` | 业务操作审计的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-log/src/main/java/org/` | 业务操作审计的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-log/src/main/java/org/dromara/` | 业务操作审计的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-log/src/main/java/org/dromara/common/` | 业务操作审计所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-log/src/main/java/org/dromara/common/log/` | 业务操作审计的顶层包。用注解、切面、事件与远程日志服务记录业务操作和登录事件。 | — |
| `ruoyi-common/ruoyi-common-log/src/main/java/org/dromara/common/log/annotation/` | 业务操作审计 · 供业务类、方法或字段声明行为的注解。 | `Log.java` |
| `ruoyi-common/ruoyi-common-log/src/main/java/org/dromara/common/log/aspect/` | 业务操作审计 · 通过切面对调用前后进行增强。 | `LogAspect.java` |
| `ruoyi-common/ruoyi-common-log/src/main/java/org/dromara/common/log/enums/` | 业务操作审计 · 约束状态、策略和类型的取值。 | `BusinessStatus.java` `BusinessType.java` `OperatorType.java` |
| `ruoyi-common/ruoyi-common-log/src/main/java/org/dromara/common/log/event/` | 登录和操作日志事件及其监听器，最终交给 RemoteLogService。 | `LogEventListener.java` `LoginInfoEvent.java` `OperLogEvent.java` |
| `ruoyi-common/ruoyi-common-log/src/main/resources/` | 业务操作审计的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-log/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-log/src/main/resources/META-INF/spring/` | 业务操作审计的自动配置候选类为 LogEventListener、LogAspect。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-log/src/test/` | 业务操作审计的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-log/src/test/java/` | 业务操作审计的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-log/src/test/java/org/` | 业务操作审计测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-log/src/test/java/org/dromara/` | 业务操作审计测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-log/src/test/java/org/dromara/common/` | 业务操作审计测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-log/src/test/java/org/dromara/common/log/` | 业务操作审计测试包 org.dromara.common.log。测试主题包括 LogFunction。 | `LogFunctionTest.java` |

#### ruoyi-common-logstash　集中采集

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-logstash/` | 集中采集。提供 Logback 的 Logstash 输出配置与编码器依赖，属于资源型模块。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-logstash/src/main/` | 集中采集的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-logstash/src/main/resources/` | 集中采集的类路径资源，打入公共 JAR。 | `logback-logstash.xml` |

#### ruoyi-common-mail　邮件发送

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-mail/` | 邮件发送。装配邮件参数和构造器，封装收件人、正文与附件发送能力。仓库资源配置默认关闭邮件。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-mail/src/main/` | 邮件发送的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-mail/src/main/java/` | 邮件发送的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-mail/src/main/java/org/` | 邮件发送的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-mail/src/main/java/org/dromara/` | 邮件发送的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-mail/src/main/java/org/dromara/common/` | 邮件发送所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-mail/src/main/java/org/dromara/common/mail/` | 邮件发送的顶层包。装配邮件参数和构造器，封装收件人、正文与附件发送能力。仓库资源配置默认关闭邮件。 | — |
| `ruoyi-common/ruoyi-common-mail/src/main/java/org/dromara/common/mail/config/` | 邮件发送的配置入口。装配邮件参数和构造器，封装收件人、正文与附件发送能力。仓库资源配置默认关闭邮件。 | `MailConfiguration.java` |
| `ruoyi-common/ruoyi-common-mail/src/main/java/org/dromara/common/mail/config/properties/` | 邮件发送 · 将外部配置绑定为有类型的属性对象。 | `MailProperties.java` |
| `ruoyi-common/ruoyi-common-mail/src/main/java/org/dromara/common/mail/core/` | 邮件发送 · 本模块主要接口和实现，供上层配置或业务代码使用。 | `MailBuilder.java` |
| `ruoyi-common/ruoyi-common-mail/src/main/resources/` | 邮件发送的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-mail/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-mail/src/main/resources/META-INF/spring/` | 邮件发送的自动配置候选类为 MailConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-mail/src/test/` | 邮件发送的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-mail/src/test/java/` | 邮件发送的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-mail/src/test/java/org/` | 邮件发送测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mail/src/test/java/org/dromara/` | 邮件发送测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mail/src/test/java/org/dromara/common/` | 邮件发送测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mail/src/test/java/org/dromara/common/mail/` | 邮件发送测试包 org.dromara.common.mail。测试主题包括 MailProperties。 | `MailPropertiesTest.java` |

#### ruoyi-common-mcp　MCP 客户端与服务端

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-mcp/` | MCP 客户端与服务端。引入 Spring AI MCP Web MVC 服务端和客户端，提供工具调用、资源读取和结果封装。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-mcp/src/main/` | MCP 客户端与服务端的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/main/java/` | MCP 客户端与服务端的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/main/java/org/` | MCP 客户端与服务端的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/main/java/org/dromara/` | MCP 客户端与服务端的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/main/java/org/dromara/common/` | MCP 客户端与服务端所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/main/java/org/dromara/common/mcp/` | MCP 客户端与服务端的顶层包。引入 Spring AI MCP Web MVC 服务端和客户端，提供工具调用、资源读取和结果封装。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/main/java/org/dromara/common/mcp/config/` | MCP 客户端与服务端的配置入口。引入 Spring AI MCP Web MVC 服务端和客户端，提供工具调用、资源读取和结果封装。 | `McpAutoConfiguration.java` |
| `ruoyi-common/ruoyi-common-mcp/src/main/java/org/dromara/common/mcp/core/` | MCP 客户端与服务端 · 本模块主要接口和实现，供上层配置或业务代码使用。 | `McpClientTemplate.java` `McpResourceReadResult.java` `McpToolCallResult.java` |
| `ruoyi-common/ruoyi-common-mcp/src/main/resources/` | MCP 客户端与服务端的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/main/resources/META-INF/spring/` | MCP 客户端与服务端的自动配置候选类为 McpAutoConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-mcp/src/test/` | MCP 客户端与服务端的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/test/java/` | MCP 客户端与服务端的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/test/java/org/` | MCP 客户端与服务端测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/test/java/org/dromara/` | MCP 客户端与服务端测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/test/java/org/dromara/common/` | MCP 客户端与服务端测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mcp/src/test/java/org/dromara/common/mcp/` | MCP 客户端与服务端测试包 org.dromara.common.mcp。测试主题包括 McpResult。 | `McpResultTest.java` |

#### ruoyi-common-mqtt　设备消息接入

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-mqtt/` | 设备消息接入。基于 mica-mqtt 封装客户端、连接与全局消息监听，demo 中有使用入口。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-mqtt/src/main/` | 设备消息接入的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/main/java/` | 设备消息接入的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/main/java/org/` | 设备消息接入的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/main/java/org/dromara/` | 设备消息接入的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/main/java/org/dromara/common/` | 设备消息接入所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/main/java/org/dromara/common/mqtt/` | 设备消息接入的顶层包。基于 mica-mqtt 封装客户端、连接与全局消息监听，demo 中有使用入口。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/main/java/org/dromara/common/mqtt/config/` | 设备消息接入的配置入口。基于 mica-mqtt 封装客户端、连接与全局消息监听，demo 中有使用入口。 | `MqttAutoConfiguration.java` |
| `ruoyi-common/ruoyi-common-mqtt/src/main/java/org/dromara/common/mqtt/listener/` | 设备消息接入 · 监听应用事件、组件回调或导入过程。 | `MqttClientConnectListener.java` `MqttClientGlobalMessageListener.java` |
| `ruoyi-common/ruoyi-common-mqtt/src/main/resources/` | 设备消息接入的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/main/resources/META-INF/spring/` | 设备消息接入的自动配置候选类为 MqttAutoConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-mqtt/src/test/` | 设备消息接入的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/test/java/` | 设备消息接入的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/test/java/org/` | 设备消息接入测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/test/java/org/dromara/` | 设备消息接入测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/test/java/org/dromara/common/` | 设备消息接入测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mqtt/src/test/java/org/dromara/common/mqtt/` | 设备消息接入测试包 org.dromara.common.mqtt。测试主题包括 MqttAutoConfiguration。 | `MqttAutoConfigurationTest.java` |

#### ruoyi-common-mybatis　数据库访问

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-mybatis/` | 数据库访问。扩展 MyBatis-Plus 和 MPJ，提供主键、公共字段、分页、链式查询、联表、数据权限、SQL 日志与动态数据源端点。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/` | 数据库访问的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/` | 数据库访问的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/` | 数据库访问涉及的第三方包路径，核查同包名的项目适配实现。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/baomidou/` | 动态数据源 Actuator 端点 DynamicDataSourceEndpoint。项目中的适配代码使用第三方包路径 com.baomidou。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/baomidou/dynamic/` | 动态数据源 Actuator 端点 DynamicDataSourceEndpoint。项目中的适配代码使用第三方包路径 com.baomidou.dynamic。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/baomidou/dynamic/datasource/` | 动态数据源 Actuator 端点 DynamicDataSourceEndpoint。项目中的适配代码使用第三方包路径 com.baomidou.dynamic.datasource。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/baomidou/dynamic/datasource/spring/` | 动态数据源 Actuator 端点 DynamicDataSourceEndpoint。项目中的适配代码使用第三方包路径 com.baomidou.dynamic.datasource.spring。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/baomidou/dynamic/datasource/spring/boot/` | 动态数据源 Actuator 端点 DynamicDataSourceEndpoint。项目中的适配代码使用第三方包路径 com.baomidou.dynamic.datasource.spring.boot。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/baomidou/dynamic/datasource/spring/boot/autoconfigure/` | 动态数据源 Actuator 端点 DynamicDataSourceEndpoint。项目中的适配代码使用第三方包路径 com.baomidou.dynamic.datasource.spring.boot.autoconfigure。 | `DynamicDataSourceEndpoint.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/github/` | 联表查询 SQL 注入器 MPJSqlInjector。项目中的适配代码使用第三方包路径 com.github。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/github/yulichang/` | 联表查询 SQL 注入器 MPJSqlInjector。项目中的适配代码使用第三方包路径 com.github.yulichang。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/com/github/yulichang/injector/` | 联表查询 SQL 注入器 MPJSqlInjector。项目中的适配代码使用第三方包路径 com.github.yulichang.injector。 | `MPJSqlInjector.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/` | 数据库访问的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/` | 数据库访问的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/` | 数据库访问所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/` | 数据库访问的顶层包。扩展 MyBatis-Plus 和 MPJ，提供主键、公共字段、分页、链式查询、联表、数据权限、SQL 日志与动态数据源端点。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/annotation/` | 数据库访问 · 供业务类、方法或字段声明行为的注解。 | `DataColumn.java` `DataPermission.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/aspect/` | 建立并维护 @DataPermission 调用上下文。 | `DataPermissionAdvice.java` `DataPermissionPointcut.java` `DataPermissionPointcutAdvisor.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/config/` | 数据库访问的配置入口。扩展 MyBatis-Plus 和 MPJ，提供主键、公共字段、分页、链式查询、联表、数据权限、SQL 日志与动态数据源端点。 | `MybatisPlusConfiguration.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/config/properties/` | 数据库访问 · 将外部配置绑定为有类型的属性对象。 | `SqlLogProperties.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/core/` | 数据库访问 · 本模块主要接口和实现，供上层配置或业务代码使用。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/core/domain/` | 数据库访问 · 公共实体基类和数据权限访问模型。 | `BaseEntity.java` `DataPermissionAccess.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/core/mapper/` | 数据库访问 · 扩展基础 Mapper 和 Lambda CRUD 链，提供 VO 查询、分页等能力。 | `BaseMapperPlus.java` `LambdaCrudChainWrapper.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/core/page/` | 数据库访问 · 把请求页码、大小与排序转成分页参数。 | `PageQuery.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/core/query/` | 数据库访问 · Lambda 查询、联表、聚合、子查询和参数格式化工具。 | `AggregateLambdaQueryWrapper.java` `AggregateSelectUtils.java` `LambdaJoinQueryBuilder.java` `LambdaQueryBuilder.java` `LambdaQueryCondition.java` `QueryBuilder.java` `SqlAggregateFunction.java` `SqlParamFormatter.java` `SubQuery.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/enums/` | 数据库访问 · 约束状态、策略和类型的取值。 | `DataBaseType.java` `DataScopeType.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/filter/` | 在 Dubbo 调用中传递数据权限相关上下文。 | `DubboDataPermissionFilter.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/handler/` | 填充公共字段、生成数据权限条件、处理异常和表元信息。 | `InjectionMetaObjectHandler.java` `MybatisExceptionHandler.java` `PlusDataPermissionHandler.java` `PlusPostInitTableInfoHandler.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/helper/` | 数据库访问 · 封装模块内常用操作或线程上下文访问。 | `DataBaseHelper.java` `DataPermissionHelper.java` `DataPermissionIgnoreContext.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/interceptor/` | 将数据范围附加到 SQL，按配置记录 SQL。 | `PlusDataPermissionInterceptor.java` `SqlLogInterceptor.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/service/` | 数据库访问 · 本地业务接口或通用服务门面。 | `SysDataScopeService.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/java/org/dromara/common/mybatis/utils/` | 数据库访问 · 本模块提供给调用方的操作工具。 | `IdGeneratorUtil.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/resources/` | 数据库访问的类路径资源，打入公共 JAR。 | `common-mybatis.yml` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/main/resources/META-INF/dubbo/` | Dubbo 扩展点映射，例如过滤器或负载均衡实现。 | `org.apache.dubbo.rpc.Filter` |
| `ruoyi-common/ruoyi-common-mybatis/src/main/resources/META-INF/spring/` | 数据库访问的自动配置候选类为 MybatisPlusConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-mybatis/src/test/` | 数据库访问的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/` | 数据库访问的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/` | 数据库访问测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/dromara/` | 数据库访问测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/dromara/common/` | 数据库访问测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/dromara/common/mybatis/` | 数据库访问测试包 org.dromara.common.mybatis。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/dromara/common/mybatis/core/` | 数据库访问测试包 org.dromara.common.mybatis.core。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/dromara/common/mybatis/core/mapper/` | 数据库访问测试包 org.dromara.common.mybatis.core.mapper。测试主题包括 LambdaCrudChainWrapper、MybatisPlusH2Integration。 | `LambdaCrudChainWrapperTest.java` `MybatisPlusH2IntegrationTest.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/dromara/common/mybatis/core/page/` | 数据库访问测试包 org.dromara.common.mybatis.core.page。测试主题包括 PageQuery。 | `PageQueryTest.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/dromara/common/mybatis/core/query/` | 数据库访问测试包 org.dromara.common.mybatis.core.query。测试主题包括 AggregateSelectUtils、LambdaJoinQueryBuilder、LambdaQueryBuilder。 | `AggregateSelectUtilsTest.java` `LambdaJoinQueryBuilderTest.java` `LambdaQueryBuilderTest.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/dromara/common/mybatis/helper/` | 数据库访问测试包 org.dromara.common.mybatis.helper。测试主题包括 DataPermissionHelper、MybatisUtilityContract。 | `DataPermissionHelperTest.java` `MybatisUtilityContractTest.java` |
| `ruoyi-common/ruoyi-common-mybatis/src/test/java/org/dromara/common/mybatis/interceptor/` | 数据库访问测试包 org.dromara.common.mybatis.interceptor。测试主题包括 SqlLogInterceptor。 | `SqlLogInterceptorTest.java` |

#### ruoyi-common-nacos　服务发现与配置

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-nacos/` | 服务发现与配置。仅用 POM 引入服务发现和配置客户端，服务名、命名空间与 Data ID 在应用配置里设置。 | `pom.xml` |

#### ruoyi-common-oss　对象存储客户端

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-oss/` | 对象存储客户端。封装 S3 兼容客户端、桶访问策略、上传下载、异步任务和实例工厂。元数据业务属于 resource。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-oss/src/main/` | 对象存储客户端的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-oss/src/main/java/` | 对象存储客户端的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/` | 对象存储客户端的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/` | 对象存储客户端的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/` | 对象存储客户端所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/` | 对象存储客户端的顶层包。封装 S3 兼容客户端、桶访问策略、上传下载、异步任务和实例工厂。元数据业务属于 resource。 | — |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/client/` | 对象存储客户端 · S3 兼容客户端接口、抽象与默认实现。 | `AbstractOssClientImpl.java` `DefaultOssClientImpl.java` `OssClient.java` |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/config/` | 对象存储客户端的配置入口。封装 S3 兼容客户端、桶访问策略、上传下载、异步任务和实例工厂。元数据业务属于 resource。 | `AccessControlPolicyConfig.java` `Config.java` `OssAsyncExecutorConfig.java` `OssClientConfig.java` |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/constant/` | 对象存储客户端 · 共享常量、缓存键或约定标识。 | `OssConstant.java` |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/enums/` | 对象存储客户端 · 约束状态、策略和类型的取值。 | `AccessPolicy.java` |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/exception/` | 对象存储客户端 · 业务异常类型和分类。 | `S3StorageException.java` |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/factory/` | 按存储配置标识选取或清理 OSS 客户端。 | `OssFactory.java` |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/io/` | 对象存储客户端 · 订阅对象下载数据并写入输出流。 | `OutputStreamDownloadSubscriber.java` |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/model/` | 对象存储客户端 · 上传下载结果、选项与异步处理模型。 | `GetObjectResult.java` `HandleAsyncResult.java` `Options.java` `PutObjectResult.java` |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/properties/` | 对象存储客户端 · 外部参数、开关和超时等配置的绑定对象。 | `OssProperties.java` |
| `ruoyi-common/ruoyi-common-oss/src/main/java/org/dromara/common/oss/util/` | 对象存储客户端 · 本模块专用辅助函数。 | `BucketUrlUtil.java` |
| `ruoyi-common/ruoyi-common-oss/src/test/` | 对象存储客户端的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-oss/src/test/java/` | 对象存储客户端的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-oss/src/test/java/org/` | 对象存储客户端测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-oss/src/test/java/org/dromara/` | 对象存储客户端测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-oss/src/test/java/org/dromara/common/` | 对象存储客户端测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-oss/src/test/java/org/dromara/common/oss/` | 对象存储客户端测试包 org.dromara.common.oss。测试主题包括 OssFunction。 | `OssFunctionTest.java` |

#### ruoyi-common-prometheus　运行指标

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-prometheus/` | 运行指标。引入 Actuator 和 Micrometer Prometheus registry，供指标采集使用。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-prometheus/src/main/` | 运行指标的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-prometheus/src/main/java/` | 运行指标的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-prometheus/src/main/java/org/` | 运行指标的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-prometheus/src/main/java/org/dromara/` | 运行指标的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-prometheus/src/main/java/org/dromara/common/` | 运行指标所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-prometheus/src/main/java/org/dromara/common/prometheus/` | 运行指标的顶层包。引入 Actuator 和 Micrometer Prometheus registry，供指标采集使用。 | — |
| `ruoyi-common/ruoyi-common-prometheus/src/main/java/org/dromara/common/prometheus/config/` | 运行指标的配置入口。引入 Actuator 和 Micrometer Prometheus registry，供指标采集使用。 | `PrometheusConfiguration.java` |
| `ruoyi-common/ruoyi-common-prometheus/src/main/resources/` | 运行指标的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-prometheus/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-prometheus/src/main/resources/META-INF/spring/` | 运行指标的自动配置候选类为 PrometheusConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |

#### ruoyi-common-push　客户端实时推送

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-push/` | 客户端实时推送。按配置装配 SSE 或 WebSocket，按用户管理本机连接，使用 Redis 主题让多个资源服务实例分发消息。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-push/src/main/` | 客户端实时推送的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-push/src/main/java/` | 客户端实时推送的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/` | 客户端实时推送的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/` | 客户端实时推送的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/` | 客户端实时推送所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/` | 客户端实时推送的顶层包。按配置装配 SSE 或 WebSocket，按用户管理本机连接，使用 Redis 主题让多个资源服务实例分发消息。 | — |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/annotation/` | 客户端实时推送 · 供业务类、方法或字段声明行为的注解。 | `ConditionalOnMessageTransport.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/condition/` | 客户端实时推送 · 判断应当装配哪种消息传输实现。 | `MessageTransportCondition.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/config/` | 客户端实时推送的配置入口。按配置装配 SSE 或 WebSocket，按用户管理本机连接，使用 Redis 主题让多个资源服务实例分发消息。 | `MessageAutoConfiguration.java` `MessageSseConfiguration.java` `MessageWebSocketConfiguration.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/constant/` | 客户端实时推送 · 共享常量、缓存键或约定标识。 | `MessageConstants.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/controller/` | 条件装配的 SSE 建连与断连入口，实际路径来自 resource 的 message.path。 | `SseController.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/core/` | 推送会话抽象和本机 SSE、WebSocket 连接管理器。 | `PushSessionManager.java` `SseEmitterSessionManager.java` `WebSocketSessionManager.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/dto/` | 客户端实时推送 · 推送目标、消息正文和附加数据的传输结构。 | `PushDTO.java` `PushPayloadDTO.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/enums/` | 客户端实时推送 · 约束状态、策略和类型的取值。 | `MessageTransportEnum.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/handler/` | 客户端实时推送 · 处理请求、框架回调或异常。 | `PlusWebSocketHandler.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/helper/` | 区分发给本机连接的 send 和跨实例广播的 publish。 | `PushHelper.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/interceptor/` | 客户端实时推送 · 在框架拦截点执行附加处理。 | `PlusWebSocketInterceptor.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/listener/` | 订阅 Redis 主题，将目标用户消息分发到本机仍在线的连接。 | `MessageTopicListener.java` |
| `ruoyi-common/ruoyi-common-push/src/main/java/org/dromara/common/push/properties/` | 客户端实时推送 · 外部参数、开关和超时等配置的绑定对象。 | `MessageProperties.java` |
| `ruoyi-common/ruoyi-common-push/src/main/resources/` | 客户端实时推送的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-push/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-push/src/main/resources/META-INF/spring/` | 客户端实时推送的自动配置候选类为 MessageAutoConfiguration、MessageSseConfiguration、MessageWebSocketConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-push/src/test/` | 客户端实时推送的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-push/src/test/java/` | 客户端实时推送的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-push/src/test/java/org/` | 客户端实时推送测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-push/src/test/java/org/dromara/` | 客户端实时推送测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-push/src/test/java/org/dromara/common/` | 客户端实时推送测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-push/src/test/java/org/dromara/common/push/` | 客户端实时推送测试包 org.dromara.common.push。测试主题包括 PushFunction。 | `PushFunctionTest.java` |

#### ruoyi-common-redis　共享缓存与并发

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-redis/` | 共享缓存与并发。Redisson、Spring Cache 与 Caffeine 装饰器，另含分布式锁、限流、重复提交校验、序列号和发布订阅工具。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-redis/src/main/` | 共享缓存与并发的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-redis/src/main/java/` | 共享缓存与并发的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/` | 共享缓存与并发的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/` | 共享缓存与并发的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/` | 共享缓存与并发所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/redis/` | 共享缓存与并发的顶层包。Redisson、Spring Cache 与 Caffeine 装饰器，另含分布式锁、限流、重复提交校验、序列号和发布订阅工具。 | — |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/redis/annotation/` | 共享缓存与并发 · 供业务类、方法或字段声明行为的注解。 | `RateLimiter.java` `RepeatSubmit.java` |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/redis/aspectj/` | 处理 @RateLimiter 和 @RepeatSubmit。 | `RateLimiterAspect.java` `RepeatSubmitAspect.java` |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/redis/config/` | 共享缓存与并发的配置入口。Redisson、Spring Cache 与 Caffeine 装饰器，另含分布式锁、限流、重复提交校验、序列号和发布订阅工具。 | `CacheConfiguration.java` `IdempotentAutoConfiguration.java` `Lock4jConfiguration.java` `RateLimiterConfig.java` `RedisConfiguration.java` |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/redis/config/properties/` | 共享缓存与并发 · 将外部配置绑定为有类型的属性对象。 | `RedissonProperties.java` |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/redis/enums/` | 共享缓存与并发 · 约束状态、策略和类型的取值。 | `LimitType.java` |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/redis/handler/` | 共享缓存与并发 · 处理请求、框架回调或异常。 | `KeyPrefixHandler.java` `RedisExceptionHandler.java` |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/redis/manager/` | 共享缓存与并发 · Spring Cache 管理器和 Caffeine 本地缓存装饰器。 | `CaffeineCacheDecorator.java` `PlusSpringCacheManager.java` |
| `ruoyi-common/ruoyi-common-redis/src/main/java/org/dromara/common/redis/utils/` | 共享缓存与并发 · 本模块提供给调用方的操作工具。 | `CacheUtils.java` `RedisUtils.java` `SequenceUtils.java` |
| `ruoyi-common/ruoyi-common-redis/src/main/resources/` | 共享缓存与并发的类路径资源，打入公共 JAR。 | `spel-extension.json` |
| `ruoyi-common/ruoyi-common-redis/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-redis/src/main/resources/META-INF/spring/` | 共享缓存与并发的自动配置候选类为 RedisConfiguration、CacheConfiguration、IdempotentAutoConfiguration、RateLimiterConfig、Lock4jConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-redis/src/test/` | 共享缓存与并发的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-redis/src/test/java/` | 共享缓存与并发的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-redis/src/test/java/org/` | 共享缓存与并发测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-redis/src/test/java/org/dromara/` | 共享缓存与并发测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-redis/src/test/java/org/dromara/common/` | 共享缓存与并发测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-redis/src/test/java/org/dromara/common/redis/` | 共享缓存与并发测试包 org.dromara.common.redis。测试主题包括 RedisAspectContract、RedisConfiguration、RedisFunction。 | `RedisAspectContractTest.java` `RedisConfigurationTest.java` `RedisFunctionTest.java` |
| `ruoyi-common/ruoyi-common-redis/src/test/java/org/dromara/common/redis/manager/` | 共享缓存与并发测试包 org.dromara.common.redis.manager。测试主题包括 CaffeineCacheDecorator、PlusSpringCacheManager。 | `CaffeineCacheDecoratorTest.java` `PlusSpringCacheManagerTest.java` |

#### ruoyi-common-satoken　会话与授权数据

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-satoken/` | 会话与授权数据。封装登录上下文和 Token Session。PlusSaTokenDao 对接 Redis 与短时本地缓存，SaPermissionImpl 提取权限和角色。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-satoken/src/main/` | 会话与授权数据的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/` | 会话与授权数据的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/` | 会话与授权数据的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/dromara/` | 会话与授权数据的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/dromara/common/` | 会话与授权数据所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/dromara/common/satoken/` | 会话与授权数据的顶层包。封装登录上下文和 Token Session。PlusSaTokenDao 对接 Redis 与短时本地缓存，SaPermissionImpl 提取权限和角色。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/dromara/common/satoken/config/` | 会话与授权数据的配置入口。封装登录上下文和 Token Session。PlusSaTokenDao 对接 Redis 与短时本地缓存，SaPermissionImpl 提取权限和角色。 | `SaTokenConfiguration.java` |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/dromara/common/satoken/core/` | 会话与授权数据 · 本模块主要接口和实现，供上层配置或业务代码使用。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/dromara/common/satoken/core/dao/` | 会话与授权数据 · 持久化适配，将上层接口接到缓存或存储实现。 | `PlusSaTokenDao.java` |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/dromara/common/satoken/core/service/` | 会话与授权数据 · 为 Sa-Token 提供角色及权限集合。 | `SaPermissionImpl.java` |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/dromara/common/satoken/handler/` | 会话与授权数据 · 处理请求、框架回调或异常。 | `SaTokenExceptionHandler.java` |
| `ruoyi-common/ruoyi-common-satoken/src/main/java/org/dromara/common/satoken/utils/` | 会话与授权数据 · 本模块提供给调用方的操作工具。 | `LoginHelper.java` |
| `ruoyi-common/ruoyi-common-satoken/src/main/resources/` | 会话与授权数据的类路径资源，打入公共 JAR。 | `common-satoken.yml` |
| `ruoyi-common/ruoyi-common-satoken/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/main/resources/META-INF/spring/` | 会话与授权数据的自动配置候选类为 SaTokenConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-satoken/src/test/` | 会话与授权数据的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/test/java/` | 会话与授权数据的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/test/java/org/` | 会话与授权数据测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/test/java/org/dromara/` | 会话与授权数据测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/test/java/org/dromara/common/` | 会话与授权数据测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-satoken/src/test/java/org/dromara/common/satoken/` | 会话与授权数据测试包 org.dromara.common.satoken。测试主题包括 SaTokenFunction。 | `SaTokenFunctionTest.java` |

#### ruoyi-common-seata　分布式事务接入

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-seata/` | 分布式事务接入。引入 Seata starter 与 Dubbo 过滤器，提供 HTTP XID 透传适配。当前公共配置禁用 Seata。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-seata/src/main/` | 分布式事务接入的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/` | 分布式事务接入的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/com/` | 分布式事务接入涉及的第三方包路径，核查同包名的项目适配实现。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/com/alibaba/` | Seata 的 HTTP XID 透传适配。项目中的适配代码使用第三方包路径 com.alibaba。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/com/alibaba/cloud/` | Seata 的 HTTP XID 透传适配。项目中的适配代码使用第三方包路径 com.alibaba.cloud。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/com/alibaba/cloud/seata/` | Seata 的 HTTP XID 透传适配。项目中的适配代码使用第三方包路径 com.alibaba.cloud.seata。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/com/alibaba/cloud/seata/rest/` | Seata 的 HTTP XID 透传适配。项目中的适配代码使用第三方包路径 com.alibaba.cloud.seata.rest。 | `SeataRestTemplateInterceptor.java` |
| `ruoyi-common/ruoyi-common-seata/src/main/java/com/alibaba/cloud/seata/web/` | Seata 的 HTTP XID 透传适配。项目中的适配代码使用第三方包路径 com.alibaba.cloud.seata.web。 | `SeataHandlerInterceptor.java` |
| `ruoyi-common/ruoyi-common-seata/src/main/java/org/` | 分布式事务接入的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/org/dromara/` | 分布式事务接入的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/org/dromara/common/` | 分布式事务接入所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/org/dromara/common/seata/` | 分布式事务接入的顶层包。引入 Seata starter 与 Dubbo 过滤器，提供 HTTP XID 透传适配。当前公共配置禁用 Seata。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/java/org/dromara/common/seata/config/` | 分布式事务接入的配置入口。引入 Seata starter 与 Dubbo 过滤器，提供 HTTP XID 透传适配。当前公共配置禁用 Seata。 | `SeataConfiguration.java` |
| `ruoyi-common/ruoyi-common-seata/src/main/resources/` | 分布式事务接入的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-seata/src/main/resources/META-INF/spring/` | 分布式事务接入的自动配置候选类为 SeataConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |

#### ruoyi-common-security　服务侧访问校验

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-security/` | 服务侧访问校验。注册 SaInterceptor 处理权限注解。按配置校验网关 Same-Token，单独处理 Actuator 认证。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-security/src/main/` | 服务侧访问校验的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-security/src/main/java/` | 服务侧访问校验的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-security/src/main/java/org/` | 服务侧访问校验的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-security/src/main/java/org/dromara/` | 服务侧访问校验的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-security/src/main/java/org/dromara/common/` | 服务侧访问校验所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-security/src/main/java/org/dromara/common/security/` | 服务侧访问校验的顶层包。注册 SaInterceptor 处理权限注解。按配置校验网关 Same-Token，单独处理 Actuator 认证。 | — |
| `ruoyi-common/ruoyi-common-security/src/main/java/org/dromara/common/security/config/` | 服务侧访问校验的配置入口。注册 SaInterceptor 处理权限注解。按配置校验网关 Same-Token，单独处理 Actuator 认证。 | `SecurityConfiguration.java` |
| `ruoyi-common/ruoyi-common-security/src/main/resources/` | 服务侧访问校验的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-security/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-security/src/main/resources/META-INF/spring/` | 服务侧访问校验的自动配置候选类为 SecurityConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-security/src/test/` | 服务侧访问校验的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-security/src/test/java/` | 服务侧访问校验的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-security/src/test/java/org/` | 服务侧访问校验测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-security/src/test/java/org/dromara/` | 服务侧访问校验测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-security/src/test/java/org/dromara/common/` | 服务侧访问校验测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-security/src/test/java/org/dromara/common/security/` | 服务侧访问校验测试包 org.dromara.common.security。测试主题包括 SecurityConfiguration。 | `SecurityConfigurationTest.java` |

#### ruoyi-common-sensitive　输出脱敏

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-sensitive/` | 输出脱敏。按字段策略和权限决定邮箱、手机等值的显示形式，接入 JSON 增强。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-sensitive/src/main/` | 输出脱敏的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/main/java/` | 输出脱敏的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/main/java/org/` | 输出脱敏的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/main/java/org/dromara/` | 输出脱敏的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/main/java/org/dromara/common/` | 输出脱敏所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/main/java/org/dromara/common/sensitive/` | 输出脱敏的顶层包。按字段策略和权限决定邮箱、手机等值的显示形式，接入 JSON 增强。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/main/java/org/dromara/common/sensitive/annotation/` | 输出脱敏 · 供业务类、方法或字段声明行为的注解。 | `Sensitive.java` |
| `ruoyi-common/ruoyi-common-sensitive/src/main/java/org/dromara/common/sensitive/config/` | 输出脱敏的配置入口。按字段策略和权限决定邮箱、手机等值的显示形式，接入 JSON 增强。 | `SensitiveConfig.java` |
| `ruoyi-common/ruoyi-common-sensitive/src/main/java/org/dromara/common/sensitive/core/` | 输出脱敏 · 本模块主要接口和实现，供上层配置或业务代码使用。 | `SensitiveService.java` `SensitiveStrategy.java` |
| `ruoyi-common/ruoyi-common-sensitive/src/main/java/org/dromara/common/sensitive/handler/` | 输出脱敏 · 处理请求、框架回调或异常。 | `SensitiveJsonFieldProcessor.java` |
| `ruoyi-common/ruoyi-common-sensitive/src/main/resources/` | 输出脱敏的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/main/resources/META-INF/spring/` | 输出脱敏的自动配置候选类为 SensitiveConfig。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-sensitive/src/test/` | 输出脱敏的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/test/java/` | 输出脱敏的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/test/java/org/` | 输出脱敏测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/test/java/org/dromara/` | 输出脱敏测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/test/java/org/dromara/common/` | 输出脱敏测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-sensitive/src/test/java/org/dromara/common/sensitive/` | 输出脱敏测试包 org.dromara.common.sensitive。测试主题包括 SensitiveStrategy。 | `SensitiveStrategyTest.java` |

#### ruoyi-common-service-impl　基础服务适配

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-service-impl/` | 基础服务适配。实现 core 中的字典与权限接口，内部使用系统 Dubbo 契约，让其他模块通过统一接口获取数据。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-service-impl/src/main/` | 基础服务适配的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/main/java/` | 基础服务适配的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/main/java/org/` | 基础服务适配的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/main/java/org/dromara/` | 基础服务适配的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/main/java/org/dromara/common/` | 基础服务适配所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/main/java/org/dromara/common/core/` | 基础服务适配的顶层包。实现 core 中的字典与权限接口，内部使用系统 Dubbo 契约，让其他模块通过统一接口获取数据。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/main/java/org/dromara/common/core/service/` | 抽象字典和权限查询，具体远程适配见 ruoyi-common-service-impl。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/main/java/org/dromara/common/core/service/impl/` | 通过 Dubbo 对接字典和权限查询。包名含 core，代码实际位于 service-impl 模块。 | `DictServiceImpl.java` `PermissionServiceImpl.java` |
| `ruoyi-common/ruoyi-common-service-impl/src/main/resources/` | 基础服务适配的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/main/resources/META-INF/spring/` | 基础服务适配的自动配置候选类为 DictServiceImpl、PermissionServiceImpl。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-service-impl/src/test/` | 基础服务适配的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/test/java/` | 基础服务适配的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/test/java/org/` | 基础服务适配测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/test/java/org/dromara/` | 基础服务适配测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/test/java/org/dromara/common/` | 基础服务适配测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/test/java/org/dromara/common/core/` | 基础服务适配测试包 org.dromara.common.core。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/test/java/org/dromara/common/core/service/` | 基础服务适配测试包 org.dromara.common.core.service。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-service-impl/src/test/java/org/dromara/common/core/service/impl/` | 基础服务适配测试包 org.dromara.common.core.service.impl。测试主题包括 ServiceImplFunction。 | `ServiceImplFunctionTest.java` |

#### ruoyi-common-skylog　链路日志

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-skylog/` | 链路日志。提供 SkyWalking trace 工具包和日志格式片段，调用追踪还需相应运行环境。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-skylog/src/main/` | 链路日志的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-skylog/src/main/resources/` | 链路日志的类路径资源，打入公共 JAR。 | `logback-skylog.xml` |

#### ruoyi-common-sms　短信发送

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-sms/` | 短信发送。集成 SMS4J，提供短信存储适配和异常处理，供应商参数在资源服务配置中。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-sms/src/main/` | 短信发送的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-sms/src/main/java/` | 短信发送的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-sms/src/main/java/org/` | 短信发送的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-sms/src/main/java/org/dromara/` | 短信发送的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-sms/src/main/java/org/dromara/common/` | 短信发送所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-sms/src/main/java/org/dromara/common/sms/` | 短信发送的顶层包。集成 SMS4J，提供短信存储适配和异常处理，供应商参数在资源服务配置中。 | — |
| `ruoyi-common/ruoyi-common-sms/src/main/java/org/dromara/common/sms/config/` | 短信发送的配置入口。集成 SMS4J，提供短信存储适配和异常处理，供应商参数在资源服务配置中。 | `SmsAutoConfiguration.java` |
| `ruoyi-common/ruoyi-common-sms/src/main/java/org/dromara/common/sms/core/` | 短信发送 · 本模块主要接口和实现，供上层配置或业务代码使用。 | — |
| `ruoyi-common/ruoyi-common-sms/src/main/java/org/dromara/common/sms/core/dao/` | 短信发送 · 持久化适配，将上层接口接到缓存或存储实现。 | `PlusSmsDao.java` |
| `ruoyi-common/ruoyi-common-sms/src/main/java/org/dromara/common/sms/handler/` | 短信发送 · 处理请求、框架回调或异常。 | `SmsExceptionHandler.java` |
| `ruoyi-common/ruoyi-common-sms/src/main/resources/` | 短信发送的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-sms/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-sms/src/main/resources/META-INF/spring/` | 短信发送的自动配置候选类为 SmsAutoConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-sms/src/test/` | 短信发送的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-sms/src/test/java/` | 短信发送的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-sms/src/test/java/org/` | 短信发送测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-sms/src/test/java/org/dromara/` | 短信发送测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-sms/src/test/java/org/dromara/common/` | 短信发送测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-sms/src/test/java/org/dromara/common/sms/` | 短信发送测试包 org.dromara.common.sms。测试主题包括 SmsExceptionHandler。 | `SmsExceptionHandlerTest.java` |

#### ruoyi-common-social　第三方登录

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-social/` | 第三方登录。封装 JustAuth 的平台配置、授权请求与 Redis 状态缓存，auth 负责登录流程。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-social/src/main/` | 第三方登录的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-social/src/main/java/` | 第三方登录的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-social/src/main/java/org/` | 第三方登录的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-social/src/main/java/org/dromara/` | 第三方登录的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-social/src/main/java/org/dromara/common/` | 第三方登录所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-social/src/main/java/org/dromara/common/social/` | 第三方登录的顶层包。封装 JustAuth 的平台配置、授权请求与 Redis 状态缓存，auth 负责登录流程。 | — |
| `ruoyi-common/ruoyi-common-social/src/main/java/org/dromara/common/social/config/` | 第三方登录的配置入口。封装 JustAuth 的平台配置、授权请求与 Redis 状态缓存，auth 负责登录流程。 | `SocialAutoConfiguration.java` |
| `ruoyi-common/ruoyi-common-social/src/main/java/org/dromara/common/social/config/properties/` | 第三方登录 · 将外部配置绑定为有类型的属性对象。 | `SocialLoginConfigProperties.java` `SocialProperties.java` |
| `ruoyi-common/ruoyi-common-social/src/main/java/org/dromara/common/social/utils/` | 第三方登录 · 本模块提供给调用方的操作工具。 | `AuthRedisStateCache.java` `SocialUtils.java` |
| `ruoyi-common/ruoyi-common-social/src/main/resources/` | 第三方登录的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-social/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-social/src/main/resources/META-INF/spring/` | 第三方登录的自动配置候选类为 SocialAutoConfiguration。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-social/src/test/` | 第三方登录的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-social/src/test/java/` | 第三方登录的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-social/src/test/java/org/` | 第三方登录测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-social/src/test/java/org/dromara/` | 第三方登录测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-social/src/test/java/org/dromara/common/` | 第三方登录测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-social/src/test/java/org/dromara/common/social/` | 第三方登录测试包 org.dromara.common.social。测试主题包括 SocialConfiguration、SocialUtils。 | `SocialConfigurationTest.java` `SocialUtilsTest.java` |

#### ruoyi-common-translation　字段翻译

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-translation/` | 字段翻译。把用户、部门、字典、文件标识等转换为显示值或 URL，支持批量准备数据。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-translation/src/main/` | 字段翻译的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-translation/src/main/java/` | 字段翻译的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/` | 字段翻译的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/dromara/` | 字段翻译的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/dromara/common/` | 字段翻译所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/dromara/common/translation/` | 字段翻译的顶层包。把用户、部门、字典、文件标识等转换为显示值或 URL，支持批量准备数据。 | — |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/dromara/common/translation/annotation/` | 字段翻译 · 供业务类、方法或字段声明行为的注解。 | `Translation.java` `TranslationType.java` |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/dromara/common/translation/config/` | 字段翻译的配置入口。把用户、部门、字典、文件标识等转换为显示值或 URL，支持批量准备数据。 | `TranslationConfig.java` |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/dromara/common/translation/constant/` | 字段翻译 · 共享常量、缓存键或约定标识。 | `TransConstant.java` |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/dromara/common/translation/core/` | 字段翻译 · 本模块主要接口和实现，供上层配置或业务代码使用。 | `TranslationInterface.java` |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/dromara/common/translation/core/handler/` | 字段翻译 · 在 JSON 响应增强时写入翻译结果。 | `TranslationJsonFieldProcessor.java` |
| `ruoyi-common/ruoyi-common-translation/src/main/java/org/dromara/common/translation/core/impl/` | 字段翻译 · 部门名、用户名、昵称、字典和 OSS URL 等翻译策略。 | `DeptNameTranslationImpl.java` `DictTypeTranslationImpl.java` `NicknameTranslationImpl.java` `OssUrlTranslationImpl.java` `UserNameTranslationImpl.java` |
| `ruoyi-common/ruoyi-common-translation/src/main/resources/` | 字段翻译的类路径资源，打入公共 JAR。 | — |
| `ruoyi-common/ruoyi-common-translation/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-translation/src/main/resources/META-INF/spring/` | 字段翻译的自动配置候选类为 TranslationConfig、DeptNameTranslationImpl、DictTypeTranslationImpl、OssUrlTranslationImpl、UserNameTranslationImpl、NicknameTranslationImpl。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-translation/src/test/` | 字段翻译的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-translation/src/test/java/` | 字段翻译的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-translation/src/test/java/org/` | 字段翻译测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-translation/src/test/java/org/dromara/` | 字段翻译测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-translation/src/test/java/org/dromara/common/` | 字段翻译测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-translation/src/test/java/org/dromara/common/translation/` | 字段翻译测试包 org.dromara.common.translation。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-translation/src/test/java/org/dromara/common/translation/core/` | 字段翻译测试包 org.dromara.common.translation.core。测试主题包括 TranslationInterface。 | `TranslationInterfaceTest.java` |
| `ruoyi-common/ruoyi-common-translation/src/test/java/org/dromara/common/translation/core/handler/` | 字段翻译测试包 org.dromara.common.translation.core.handler。测试主题包括 TranslationJsonFieldProcessor。 | `TranslationJsonFieldProcessorTest.java` |
| `ruoyi-common/ruoyi-common-translation/src/test/java/org/dromara/common/translation/core/impl/` | 字段翻译测试包 org.dromara.common.translation.core.impl。测试主题包括 TranslationImplementations。 | `TranslationImplementationsTest.java` |

#### ruoyi-common-web　Web 公共处理

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-common/ruoyi-common-web/` | Web 公共处理。MVC 控制器基类、异常处理、资源与国际化配置、XSS 过滤及响应增强，提供共用日志配置和 IP 库。 | `pom.xml` |
| `ruoyi-common/ruoyi-common-web/src/main/` | Web 公共处理的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-common/ruoyi-common-web/src/main/java/` | Web 公共处理的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/` | Web 公共处理的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/dromara/` | Web 公共处理的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/dromara/common/` | Web 公共处理所属的共享包命名空间 org.dromara.common。 | — |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/dromara/common/web/` | Web 公共处理的顶层包。MVC 控制器基类、异常处理、资源与国际化配置、XSS 过滤及响应增强，提供共用日志配置和 IP 库。 | — |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/dromara/common/web/advice/` | Web 公共处理 · 统一响应体增强入口，串联 JSON 字段处理。 | `ResponseEnhancementAdvice.java` |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/dromara/common/web/config/` | Web 公共处理的配置入口。MVC 控制器基类、异常处理、资源与国际化配置、XSS 过滤及响应增强，提供共用日志配置和 IP 库。 | `FilterConfig.java` `I18nConfig.java` `ResourcesConfig.java` |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/dromara/common/web/config/properties/` | Web 公共处理 · 将外部配置绑定为有类型的属性对象。 | `XssProperties.java` |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/dromara/common/web/core/` | 通用控制器基类及国际化语言解析器。 | `BaseController.java` `I18nLocaleResolver.java` |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/dromara/common/web/filter/` | Web 公共处理 · 请求、RPC 或消息过滤及上下文处理。 | `XssFilter.java` `XssHttpServletRequestWrapper.java` |
| `ruoyi-common/ruoyi-common-web/src/main/java/org/dromara/common/web/handler/` | Web 公共处理 · 处理请求、框架回调或异常。 | `GlobalExceptionHandler.java` |
| `ruoyi-common/ruoyi-common-web/src/main/resources/` | Web 公共处理的类路径资源，打入公共 JAR。 | `ip2region_v4.xdb` `logback-common.xml` |
| `ruoyi-common/ruoyi-common-web/src/main/resources/META-INF/` | 框架发现与加载扩展的元数据，含自动配置或 SPI 描述。 | — |
| `ruoyi-common/ruoyi-common-web/src/main/resources/META-INF/spring/` | Web 公共处理的自动配置候选类为 FilterConfig、I18nConfig、ResourcesConfig。具体是否加载取决于类路径与条件。 | `org.springframework.boot.autoconfigure.AutoConfiguration.imports` |
| `ruoyi-common/ruoyi-common-web/src/test/` | Web 公共处理的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-common/ruoyi-common-web/src/test/java/` | Web 公共处理的 Java 测试源码。 | — |
| `ruoyi-common/ruoyi-common-web/src/test/java/org/` | Web 公共处理测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-web/src/test/java/org/dromara/` | Web 公共处理测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-web/src/test/java/org/dromara/common/` | Web 公共处理测试包 org.dromara.common。下钻到子包查看测试用例。 | — |
| `ruoyi-common/ruoyi-common-web/src/test/java/org/dromara/common/web/` | Web 公共处理测试包 org.dromara.common.web。测试主题包括 WebFunction、WebInfrastructure。 | `WebFunctionTest.java` `WebInfrastructureTest.java` |

#### ruoyi-example　独立示例

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-example/` | 独立示例。两个可启动样例工程，分别演示框架集成和消息中间件。基础登录链路无需启动这两个服务。 | `pom.xml` |
| `ruoyi-example/ruoyi-demo/src/` | 框架集成示例的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-example/ruoyi-test-mq/src/` | 消息队列示例的源码根，隔离主程序与测试代码。 | — |

#### ruoyi-demo　框架集成示例

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-example/ruoyi-demo/` | 框架集成示例。演示单表、树表、导入导出、Redis、加密、脱敏、分片、ES、MQTT 和 MCP 等能力。包含独立配置及测试，外部依赖按所用示例准备。 | `README.md` `pom.xml` |
| `ruoyi-example/ruoyi-demo/src/main/` | 框架集成示例的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-example/ruoyi-demo/src/main/java/` | 框架集成示例的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-example/ruoyi-demo/src/main/java/org/` | 框架集成示例的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/` | 框架集成示例的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/` | 框架集成示例的顶层包。从 RuoYiDemoApplication.java 启动，子包按职责划分。 | `RuoYiDemoApplication.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/controller/` | 框架集成示例 HTTP 入口，对应 19 个控制器。按单表、树表、Redis、邮件、批处理、MCP 等技术场景划分样例。 | `EsCrudController.java` `MailSendController.java` `McpDemoController.java` `MqttController.java` `RedisCacheController.java` `RedisLockController.java` `RedisPubSubController.java` `SaTokenTestController.java` `SmsController.java` `Swagger3DemoController.java` `TestBatchController.java` `TestBusController.java` `TestDemoController.java` `TestEncryptController.java` `TestExcelController.java` `TestI18nController.java` `TestSensitiveController.java` `TestShardingController.java` `TestTreeController.java` `package-info.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/domain/` | 框架集成示例 · 数据库映射实体或本模块领域对象。 | `Document.java` `ShardingOrder.java` `ShardingOrderItem.java` `TestDemo.java` `TestDemoEncrypt.java` `TestTree.java` `package-info.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/domain/bo/` | 框架集成示例 · 业务输入、过滤条件与新增修改的校验对象。 | `TestDemoBo.java` `TestTreeBo.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/domain/vo/` | 框架集成示例 · 面向接口的响应视图、展示字段及导入导出结构。 | `ExportDemoVo.java` `TestDemoImportVo.java` `TestDemoVo.java` `TestTreeVo.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/esmapper/` | 框架集成示例 · 文档索引的 Easy-ES 数据访问接口。 | `DocumentMapper.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/listener/` | 框架集成示例 · 监听应用事件、组件回调或导入过程。 | `ExportDemoListener.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/mapper/` | 框架集成示例 · MyBatis 数据访问接口，查看默认方法、查询构造器和配套 XML。 | `ShardingOrderItemMapper.java` `ShardingOrderMapper.java` `TestDemoEncryptMapper.java` `TestDemoMapper.java` `TestTreeMapper.java` `package-info.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/mcp/` | 框架集成示例 · MCP 客户端服务、处理器和服务端工具示例。 | `McpDemoClientHandlers.java` `McpDemoClientService.java` `McpDemoServerTool.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/service/` | 框架集成示例 · 本地业务接口或通用服务门面。 | `IExportExcelService.java` `ITestDemoService.java` `ITestTreeService.java` `package-info.java` |
| `ruoyi-example/ruoyi-demo/src/main/java/org/dromara/demo/service/impl/` | 框架集成示例 · 执行业务规则、组织查询和写入，按方法声明处理事务。 | `ExportExcelServiceImpl.java` `SensitiveServiceImpl.java` `TestDemoServiceImpl.java` `TestTreeServiceImpl.java` `package-info.java` |
| `ruoyi-example/ruoyi-demo/src/main/resources/` | 框架集成示例的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-plus.xml` |
| `ruoyi-example/ruoyi-demo/src/main/resources/excel/` | Excel 单表、多列和多 Sheet 示例文件。 | `单列表.xlsx` `多sheet列表.xlsx` `多列表.xlsx` |
| `ruoyi-example/ruoyi-demo/src/main/resources/mapper/` | Mapper XML 资源根目录，按子模块分包。部分文件只保留命名空间。 | `package-info.md` |
| `ruoyi-example/ruoyi-demo/src/main/resources/mapper/demo/` | 框架集成示例的 MyBatis XML。带手写语句的文件为 TestDemoMapper.xml。 | `ShardingOrderItemMapper.xml` `ShardingOrderMapper.xml` `TestDemoMapper.xml` `TestTreeMapper.xml` |
| `ruoyi-example/ruoyi-demo/src/test/` | 框架集成示例的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-example/ruoyi-demo/src/test/java/` | 框架集成示例的 Java 测试源码。 | — |
| `ruoyi-example/ruoyi-demo/src/test/java/org/` | 框架集成示例测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-example/ruoyi-demo/src/test/java/org/dromara/` | 框架集成示例测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-example/ruoyi-demo/src/test/java/org/dromara/demo/` | 框架集成示例测试包 org.dromara.demo。测试主题包括 TOrder。 | `TOrderTest.java` |

#### ruoyi-test-mq　消息队列示例

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-example/ruoyi-test-mq/` | 消息队列示例。对照 RabbitMQ、RocketMQ 和 Kafka 的发送与消费，含 RabbitMQ 延时和回调、RocketMQ 事务消息等代码。 | `README.md` `pom.xml` |
| `ruoyi-example/ruoyi-test-mq/src/main/` | 消息队列示例的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-example/ruoyi-test-mq/src/main/java/` | 消息队列示例的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-example/ruoyi-test-mq/src/main/java/org/` | 消息队列示例的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-example/ruoyi-test-mq/src/main/java/org/dromara/` | 消息队列示例的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-example/ruoyi-test-mq/src/main/java/org/dromara/stream/` | 消息队列示例的顶层包。从 RuoYiTestMqApplication.java 启动，子包按职责划分。 | `RuoYiTestMqApplication.java` |
| `ruoyi-example/ruoyi-test-mq/src/main/java/org/dromara/stream/callback/` | 消息队列示例 · RabbitMQ 消息发送确认和回调处理。 | `RabbitCallback.java` |
| `ruoyi-example/ruoyi-test-mq/src/main/java/org/dromara/stream/config/` | 消息队列示例 · 配置类、自动装配与组件注册。 | `RabbitConfig.java` `RabbitTtlQueueConfig.java` |
| `ruoyi-example/ruoyi-test-mq/src/main/java/org/dromara/stream/consumer/` | 消息队列示例 · Kafka、RabbitMQ、RocketMQ 普通或事务消息消费者。 | `KafkaNormalConsumer.java` `NormalRocketConsumer.java` `RabbitConsumer.java` `TransactionRocketConsumer.java` |
| `ruoyi-example/ruoyi-test-mq/src/main/java/org/dromara/stream/controller/` | 消息队列示例 HTTP 入口，对应 1 个控制器。提供普通、延迟和事务消息的测试触发接口。 | `PushMessageController.java` |
| `ruoyi-example/ruoyi-test-mq/src/main/java/org/dromara/stream/listener/` | 消息队列示例 · 监听应用事件、组件回调或导入过程。 | `TranscationRocketListener.java` |
| `ruoyi-example/ruoyi-test-mq/src/main/java/org/dromara/stream/producer/` | 消息队列示例 · 普通、延迟和事务消息发送示例。 | `DelayRabbitProducer.java` `KafkaNormalProducer.java` `NormalRabbitProducer.java` `NormalRocketProducer.java` `TransactionRocketProducer.java` |
| `ruoyi-example/ruoyi-test-mq/src/main/resources/` | 消息队列示例的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `logback-plus.xml` |

#### ruoyi-gateway　统一网关

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-gateway/` | 统一网关。Spring Cloud Gateway Server Web MVC 运行在 Servlet 栈，工程引入 Jetty。负责白名单、登录态、客户端访问规则、转发头、请求日志、CORS 与路由，GatewayHttpClientConfig 配置下游连接池。 | `Dockerfile` `README.md` `pom.xml` |
| `ruoyi-gateway/src/` | 统一网关的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-gateway/src/main/` | 统一网关的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-gateway/src/main/java/` | 统一网关的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-gateway/src/main/java/org/` | 统一网关的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-gateway/src/main/java/org/dromara/` | 统一网关的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-gateway/src/main/java/org/dromara/gateway/` | 统一网关的顶层包。从 RuoYiGatewayApplication.java 启动，子包按职责划分。 | `RuoYiGatewayApplication.java` |
| `ruoyi-gateway/src/main/java/org/dromara/gateway/config/` | 配置跨域、语言解析与网关转发 HTTP 客户端池。 | `GatewayConfig.java` `GatewayHttpClientConfig.java` |
| `ruoyi-gateway/src/main/java/org/dromara/gateway/config/properties/` | 统一网关 · 将外部配置绑定为有类型的属性对象。 | `ApiDecryptProperties.java` `CustomGatewayProperties.java` `GatewayHttpClientProperties.java` `IgnoreWhiteProperties.java` |
| `ruoyi-gateway/src/main/java/org/dromara/gateway/filter/` | AuthFilter 处理认证，ForwardAuthFilter 附加同源校验令牌，ForwardHeadersFilter 补充转发前缀，GlobalLogFilter 记录请求。 | `AuthFilter.java` `ForwardAuthFilter.java` `ForwardHeadersFilter.java` `GlobalLogFilter.java` |
| `ruoyi-gateway/src/main/java/org/dromara/gateway/filter/support/` | 统一网关 · 缓存请求体、修改请求头所用的 Servlet 请求包装类。 | `CachedBodyHttpServletRequest.java` `MutableHttpServletRequest.java` |
| `ruoyi-gateway/src/main/java/org/dromara/gateway/handler/` | 统一网关 · 处理请求、框架回调或异常。 | `GatewayExceptionHandler.java` |
| `ruoyi-gateway/src/main/resources/` | 统一网关的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-plus.xml` |

#### ruoyi-modules　业务服务

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-modules/` | 业务服务。聚合系统、资源、代码生成、任务执行、工作流与 AI 接入 6 个服务，各自打包。 | `pom.xml` |
| `ruoyi-modules/ruoyi-ai/src/` | AI 应用接入的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-modules/ruoyi-gen/src/` | 代码生成的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-modules/ruoyi-job/src/` | 任务执行器的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-modules/ruoyi-resource/src/` | 文件与通知的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-modules/ruoyi-system/src/` | 系统管理的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-modules/ruoyi-workflow/src/` | 审批与流程的源码根，隔离主程序与测试代码。 | — |

#### ruoyi-ai　AI 应用接入

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-modules/ruoyi-ai/` | AI 应用接入。引入 Snail AI 聊天、执行器和 OpenAPI starter。显式控制器通过当前用户的 ID 和昵称注册外部身份，前端取得 openId 后加载聊天页。 | `Dockerfile` `pom.xml` |
| `ruoyi-modules/ruoyi-ai/src/main/` | AI 应用接入的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-modules/ruoyi-ai/src/main/java/` | AI 应用接入的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-modules/ruoyi-ai/src/main/java/org/` | AI 应用接入的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-ai/src/main/java/org/dromara/` | AI 应用接入的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-ai/src/main/java/org/dromara/ai/` | AI 应用接入的顶层包。从 RuoYiAiApplication.java 启动，子包按职责划分。 | `RuoYiAiApplication.java` |
| `ruoyi-modules/ruoyi-ai/src/main/java/org/dromara/ai/controller/` | AI 应用接入 HTTP 入口，对应 1 个控制器。接入用户身份，聊天 UI 另由前端 iframe 加载。 | `SnailAiController.java` |
| `ruoyi-modules/ruoyi-ai/src/main/resources/` | AI 应用接入的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `logback-plus.xml` |

#### ruoyi-gen　代码生成

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-modules/ruoyi-gen/` | 代码生成。读取数据库元数据，维护表及字段配置，按 FreeMarker 模板预览或打包 Java、Mapper XML、菜单 SQL 和 Vue 或 React 代码。 | `Dockerfile` `pom.xml` |
| `ruoyi-modules/ruoyi-gen/src/main/` | 代码生成的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-modules/ruoyi-gen/src/main/java/` | 代码生成的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/` | 代码生成的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/` | 代码生成的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/` | 代码生成的顶层包。从 RuoYiGenApplication.java 启动，子包按职责划分。 | `RuoYiGenApplication.java` |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/config/` | 监听与管理代码生成器能访问的数据源。 | `MyBatisDataSourceMonitor.java` |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/config/properties/` | 代码生成 · 将外部配置绑定为有类型的属性对象。 | `GenProperties.java` |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/constant/` | 代码生成 · 共享常量、缓存键或约定标识。 | `GenConstants.java` |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/controller/` | 代码生成 HTTP 入口，对应 1 个控制器。通过 /tool/gen 路由进入，覆盖导入、同步、预览与下载。 | `GenController.java` |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/domain/` | 代码生成 · 数据库映射实体或本模块领域对象。 | `GenTable.java` `GenTableColumn.java` |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/mapper/` | 代码生成 · MyBatis 数据访问接口，查看默认方法、查询构造器和配套 XML。 | `GenTableColumnMapper.java` `GenTableMapper.java` |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/service/` | 代码生成 · 本地业务接口或通用服务门面。 | `GenTableServiceImpl.java` `IGenTableService.java` |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/util/` | 初始化表和列属性，选择模板、组装上下文和输出路径。 | `GenUtils.java` `TemplateEngineUtils.java` |
| `ruoyi-modules/ruoyi-gen/src/main/java/org/dromara/gen/util/template/` | 代码生成 · 保存模板路径与渲染行为。 | `PathNamedTemplate.java` |
| `ruoyi-modules/ruoyi-gen/src/main/resources/` | 代码生成的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-plus.xml` |
| `ruoyi-modules/ruoyi-gen/src/main/resources/fm/` | 代码生成器实际读取的 FreeMarker 模板根。 | — |
| `ruoyi-modules/ruoyi-gen/src/main/resources/fm/java/` | 生成实体、BO、VO、Mapper、Service、实现类与 Controller。 | `bo.java.ftl` `controller.java.ftl` `domain.java.ftl` `mapper.java.ftl` `service.java.ftl` `serviceImpl.java.ftl` `vo.java.ftl` |
| `ruoyi-modules/ruoyi-gen/src/main/resources/fm/react/` | 生成 React TSX 列表、树表及 TypeScript 接口。当前前端仓库使用 Vue。 | `api.ts.ftl` `index-tree.tsx.ftl` `index.tsx.ftl` `types.ts.ftl` |
| `ruoyi-modules/ruoyi-gen/src/main/resources/fm/sql/` | 生成 MySQL、Oracle、PostgreSQL、SQL Server 菜单等 SQL。模板覆盖范围和初始化库脚本范围不同。 | `mysql.sql.ftl` `oracle.sql.ftl` `postgres.sql.ftl` `sqlserver.sql.ftl` |
| `ruoyi-modules/ruoyi-gen/src/main/resources/fm/vue/` | 生成 Vue 列表、树表、TypeScript API 和类型。 | `api.ts.ftl` `index-tree.vue.ftl` `index.vue.ftl` `types.ts.ftl` |
| `ruoyi-modules/ruoyi-gen/src/main/resources/fm/xml/` | 生成 MyBatis Mapper XML。 | `mapper.xml.ftl` |
| `ruoyi-modules/ruoyi-gen/src/main/resources/mapper/` | Mapper XML 资源根目录，按子模块分包。部分文件只保留命名空间。 | `package-info.md` |
| `ruoyi-modules/ruoyi-gen/src/main/resources/mapper/gen/` | 代码生成的 MyBatis XML。带手写语句的文件为 GenTableMapper.xml。 | `GenTableColumnMapper.xml` `GenTableMapper.xml` |

#### ruoyi-job　任务执行器

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-modules/ruoyi-job/` | 任务执行器。向 SnailJob 服务端接入任务执行能力。包含注解、类、广播、静态分片、Map、MapReduce 以及账单汇总示例。调度管理界面由另一个进程提供。 | `Dockerfile` `pom.xml` |
| `ruoyi-modules/ruoyi-job/src/main/` | 任务执行器的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-modules/ruoyi-job/src/main/java/` | 任务执行器的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-modules/ruoyi-job/src/main/java/org/` | 任务执行器的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-job/src/main/java/org/dromara/` | 任务执行器的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-job/src/main/java/org/dromara/job/` | 任务执行器的顶层包。从 RuoYiJobApplication.java 启动，子包按职责划分。 | `RuoYiJobApplication.java` |
| `ruoyi-modules/ruoyi-job/src/main/java/org/dromara/job/entity/` | 任务执行器 · 任务执行和汇总示例传递的账单 DTO。 | `BillDTO.java` |
| `ruoyi-modules/ruoyi-job/src/main/java/org/dromara/job/snailjob/` | 任务执行器 · SnailJob 任务执行器，包含分片、广播、MapReduce 和简化账单任务。 | `AlipayBillTask.java` `SummaryBillTask.java` `TestAnnoJobExecutor.java` `TestBroadcastJob.java` `TestClassJobExecutor.java` `TestMapJobAnnotation.java` `TestMapReduceAnnotation1.java` `TestStaticShardingJob.java` `WechatBillTask.java` |
| `ruoyi-modules/ruoyi-job/src/main/resources/` | 任务执行器的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-plus.xml` |

#### ruoyi-resource　文件与通知

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-modules/ruoyi-resource/` | 文件与通知。维护文件元数据和存储配置，提供邮件、短信、消息盒子和消息推送。文件内容交给对象存储，消息通过本模块装配的推送组件下发。 | `Dockerfile` `pom.xml` |
| `ruoyi-modules/ruoyi-resource/src/main/` | 文件与通知的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-modules/ruoyi-resource/src/main/java/` | 文件与通知的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/` | 文件与通知的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/` | 文件与通知的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/` | 文件与通知的顶层包。从 RuoYiResourceApplication.java 启动，子包按职责划分。 | `RuoYiResourceApplication.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/controller/` | 文件与通知 HTTP 入口，对应 5 个控制器。分别对应邮件、消息盒子、文件配置、文件和短信，SSE 入口在 common-push。 | `SysEmailController.java` `SysMessageController.java` `SysOssConfigController.java` `SysOssController.java` `SysSmsController.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/domain/` | 文件与通知 · 数据库映射实体或本模块领域对象。 | `SysMessage.java` `SysOss.java` `SysOssConfig.java` `SysOssExt.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/domain/bo/` | 文件与通知 · 业务输入、过滤条件与新增修改的校验对象。 | `SysOssBo.java` `SysOssConfigBo.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/domain/convert/` | 文件与通知 · 定义实体、BO、VO 的对象转换规则。 | `SysOssVoConvert.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/domain/vo/` | 文件与通知 · 面向接口的响应视图、展示字段及导入导出结构。 | `SysMessageBoxVo.java` `SysMessageVo.java` `SysOssConfigVo.java` `SysOssUploadVo.java` `SysOssVo.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/dubbo/` | 文件与通知的远程服务实现。对应契约在 ruoyi-api-resource，含 4 个 @DubboService 提供者。 | `RemoteFileServiceImpl.java` `RemoteMailServiceImpl.java` `RemoteMessageServiceImpl.java` `RemoteSmsServiceImpl.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/event/` | 携带 OSS 配置保存、移除和默认项变更信息。 | `OssConfigChangeEvent.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/listener/` | 监听存储配置变更，事务提交后刷新配置缓存并移除旧客户端。 | `OssConfigChangeListener.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/mapper/` | 文件与通知 · MyBatis 数据访问接口，查看默认方法、查询构造器和配套 XML。 | `SysMessageMapper.java` `SysOssConfigMapper.java` `SysOssMapper.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/runner/` | 文件与通知 · 资源服务启动时初始化 OSS 配置。 | `ResourceApplicationRunner.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/service/` | 文件与通知 · 本地业务接口或通用服务门面。 | `ISysMessageService.java` `ISysOssConfigService.java` `ISysOssService.java` |
| `ruoyi-modules/ruoyi-resource/src/main/java/org/dromara/resource/service/impl/` | 文件与通知 · 执行业务规则、组织查询和写入，按方法声明处理事务。 | `SysMessageServiceImpl.java` `SysOssConfigServiceImpl.java` `SysOssServiceImpl.java` |
| `ruoyi-modules/ruoyi-resource/src/main/resources/` | 文件与通知的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-plus.xml` |
| `ruoyi-modules/ruoyi-resource/src/main/resources/mapper/` | Mapper XML 资源根目录，按子模块分包。部分文件只保留命名空间。 | `package-info.md` |
| `ruoyi-modules/ruoyi-resource/src/main/resources/mapper/resource/` | 文件与通知的 MyBatis XML。未看到显式 CRUD 语句，优先查 Java Mapper 和 Service 中的查询构造。 | `SysMessageMapper.xml` `SysOssConfigMapper.xml` `SysOssMapper.xml` |

#### ruoyi-system　系统管理

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-modules/ruoyi-system/` | 系统管理。用户与组织、角色菜单、字典、配置、客户端、公告、第三方账号、个人中心、在线用户和审计日志。提供 12 个 Dubbo 实现。 | `Dockerfile` `pom.xml` |
| `ruoyi-modules/ruoyi-system/src/main/` | 系统管理的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-modules/ruoyi-system/src/main/java/` | 系统管理的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-modules/ruoyi-system/src/main/java/org/` | 系统管理的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/` | 系统管理的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/` | 系统管理的顶层包。从 RuoYiSystemApplication.java 启动，子包按职责划分。 | `RuoYiSystemApplication.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/controller/` | 系统管理 HTTP 入口，对应 16 个控制器。分为 system 和 monitor 子包。 | — |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/controller/monitor/` | 系统管理 · 在线用户、缓存、登录日志和操作日志接口，经 /monitor 前缀访问。 | `CacheController.java` `SysLoginInfoController.java` `SysOperlogController.java` `SysUserOnlineController.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/controller/system/` | 系统管理 · 系统管理 API，包括用户角色、部门岗位、菜单和配置，经 /system 前缀访问。 | `SysClientController.java` `SysConfigController.java` `SysDeptController.java` `SysDictDataController.java` `SysDictTypeController.java` `SysMenuController.java` `SysNoticeController.java` `SysPostController.java` `SysProfileController.java` `SysRoleController.java` `SysSocialController.java` `SysUserController.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/domain/` | 系统管理 · 数据库映射实体或本模块领域对象。 | `SysClient.java` `SysConfig.java` `SysDept.java` `SysDictData.java` `SysDictType.java` `SysLoginInfo.java` `SysMenu.java` `SysNotice.java` `SysOperLog.java` `SysPost.java` `SysRole.java` `SysRoleDept.java` `SysRoleMenu.java` `SysSocial.java` `SysUser.java` `SysUserPost.java` `SysUserRole.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/domain/bo/` | 系统管理 · 业务输入、过滤条件与新增修改的校验对象。 | `SysClientBo.java` `SysConfigBo.java` `SysDeptBo.java` `SysDictDataBo.java` `SysDictTypeBo.java` `SysLoginInfoBo.java` `SysMenuBo.java` `SysNoticeBo.java` `SysOperLogBo.java` `SysPostBo.java` `SysRoleBo.java` `SysSocialBo.java` `SysUserBo.java` `SysUserProfileBo.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/domain/convert/` | 系统管理 · 定义实体、BO、VO 的对象转换规则。 | `SysClientVoConvert.java` `SysDictDataVoConvert.java` `SysDictTypeVoConvert.java` `SysLoginInfoBoConvert.java` `SysOperLogBoConvert.java` `SysSocialBoConvert.java` `SysSocialVoConvert.java` `SysUserBoConvert.java` `SysUserVoConvert.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/domain/vo/` | 系统管理 · 面向接口的响应视图、展示字段及导入导出结构。 | `MetaVo.java` `ProfileUserVo.java` `RouterVo.java` `SysClientVo.java` `SysConfigVo.java` `SysDeptVo.java` `SysDictDataVo.java` `SysDictTypeVo.java` `SysLoginInfoVo.java` `SysMenuVo.java` `SysNoticeVo.java` `SysOperLogVo.java` `SysPostVo.java` `SysRoleMenuPermVo.java` `SysRoleVo.java` `SysSocialVo.java` `SysUserExportVo.java` `SysUserImportVo.java` `SysUserInfoVo.java` `SysUserVo.java` `UserInfoVo.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/dubbo/` | 系统管理的远程服务实现。对应契约在 ruoyi-api-system，含 12 个 @DubboService 提供者。 | `RemoteClientServiceImpl.java` `RemoteConfigServiceImpl.java` `RemoteDataScopeServiceImpl.java` `RemoteDeptServiceImpl.java` `RemoteDictServiceImpl.java` `RemoteLogServiceImpl.java` `RemotePermissionServiceImpl.java` `RemotePostServiceImpl.java` `RemoteRoleServiceImpl.java` `RemoteSocialServiceImpl.java` `RemoteTaskAssigneeServiceImpl.java` `RemoteUserServiceImpl.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/event/` | 触发在线会话清理的事件模型。 | `OnlineUserCleanEvent.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/listener/` | 处理用户 Excel 导入、部门下拉与转换、在线用户清理。 | `DeptExcelConverter.java` `DeptExcelOptions.java` `OnlineUserCleanListener.java` `SysUserImportListener.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/mapper/` | 系统管理 · MyBatis 数据访问接口，查看默认方法、查询构造器和配套 XML。 | `SysClientMapper.java` `SysConfigMapper.java` `SysDeptMapper.java` `SysDictDataMapper.java` `SysDictTypeMapper.java` `SysLoginInfoMapper.java` `SysMenuMapper.java` `SysNoticeMapper.java` `SysOperLogMapper.java` `SysPostMapper.java` `SysRoleDeptMapper.java` `SysRoleMapper.java` `SysRoleMenuMapper.java` `SysSocialMapper.java` `SysUserMapper.java` `SysUserPostMapper.java` `SysUserRoleMapper.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/service/` | 系统管理 · 本地业务接口或通用服务门面。 | `ISysClientService.java` `ISysConfigService.java` `ISysDeptService.java` `ISysDictDataService.java` `ISysDictTypeService.java` `ISysLoginInfoService.java` `ISysMenuService.java` `ISysNoticeService.java` `ISysOperLogService.java` `ISysPermissionService.java` `ISysPostService.java` `ISysRoleService.java` `ISysSocialService.java` `ISysUserService.java` |
| `ruoyi-modules/ruoyi-system/src/main/java/org/dromara/system/service/impl/` | 系统管理 · 执行业务规则、组织查询和写入，按方法声明处理事务。 | `SysClientServiceImpl.java` `SysConfigServiceImpl.java` `SysDeptServiceImpl.java` `SysDictDataServiceImpl.java` `SysDictTypeServiceImpl.java` `SysLoginInfoServiceImpl.java` `SysMenuServiceImpl.java` `SysNoticeServiceImpl.java` `SysOperLogServiceImpl.java` `SysPermissionServiceImpl.java` `SysPostServiceImpl.java` `SysRoleServiceImpl.java` `SysSensitiveServiceImpl.java` `SysSocialServiceImpl.java` `SysUserServiceImpl.java` |
| `ruoyi-modules/ruoyi-system/src/main/resources/` | 系统管理的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-plus.xml` |
| `ruoyi-modules/ruoyi-system/src/main/resources/mapper/` | Mapper XML 资源根目录，按子模块分包。部分文件只保留命名空间。 | `package-info.md` |
| `ruoyi-modules/ruoyi-system/src/main/resources/mapper/system/` | 系统管理的 MyBatis XML。未看到显式 CRUD 语句，优先查 Java Mapper 和 Service 中的查询构造。 | `SysClientMapper.xml` `SysConfigMapper.xml` `SysDeptMapper.xml` `SysDictDataMapper.xml` `SysDictTypeMapper.xml` `SysLoginInfoMapper.xml` `SysMenuMapper.xml` `SysNoticeMapper.xml` `SysOperLogMapper.xml` `SysPostMapper.xml` `SysRoleDeptMapper.xml` `SysRoleMapper.xml` `SysRoleMenuMapper.xml` `SysSocialMapper.xml` `SysUserMapper.xml` `SysUserPostMapper.xml` `SysUserRoleMapper.xml` |

#### ruoyi-workflow　审批与流程

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-modules/ruoyi-workflow/` | 审批与流程。Warm-Flow 管理流程定义、实例、任务和事件等待。LiteFlow 编排启动、办理、任务操作和实例删除步骤。含请假示例及跨服务接口。 | `Dockerfile` `pom.xml` |
| `ruoyi-modules/ruoyi-workflow/src/main/` | 审批与流程的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-modules/ruoyi-workflow/src/main/java/` | 审批与流程的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/` | 审批与流程的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/` | 审批与流程的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/` | 审批与流程的顶层包。从 RuoYiWorkflowApplication.java 启动，子包按职责划分。 | `RuoYiWorkflowApplication.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/common/` | 审批与流程 · 工作流的启用条件、常量与枚举。 | `ConditionalOnEnable.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/common/constant/` | 审批与流程 · 流程业务通用常量。 | `FlowConstant.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/common/enums/` | 审批与流程 · 节点扩展、审批人、任务操作、变量、消息及按钮权限的枚举。 | `ButtonPermissionEnum.java` `MessageTypeEnum.java` `NodeExtEnum.java` `TaskAssigneeEnum.java` `TaskAssigneeType.java` `TaskOperationEnum.java` `VariablesEnum.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/config/` | 配置 Warm-Flow 引擎的项目扩展。 | `WarmFlowConfig.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/controller/` | 审批与流程 HTTP 入口，对应 7 个控制器。可按流程分类、定义、事件等待、实例、表达式、任务和请假分别定位。 | `FlwCategoryController.java` `FlwDefinitionController.java` `FlwEventWaitController.java` `FlwInstanceController.java` `FlwSpelController.java` `FlwTaskController.java` `TestLeaveController.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/demo/` | 审批与流程 · 演示流程服务任务、订单处理、失败监听和定时检查。 | `DemoClassServiceTask.java` `DemoDelegateServiceTask.java` `DemoOrderService.java` `DemoPayFailListener.java` `DemoTimerInspectHandler.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/domain/` | 审批与流程 · 数据库映射实体或本模块领域对象。 | `FlowCategory.java` `FlowInstanceBizExt.java` `FlowSpel.java` `TestLeave.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/domain/bo/` | 审批与流程 · 业务输入、过滤条件与新增修改的校验对象。 | `BackProcessBo.java` `CompleteTaskBo.java` `FlowCancelBo.java` `FlowCategoryBo.java` `FlowCopyBo.java` `FlowEventWaitBo.java` `FlowInstanceBo.java` `FlowInvalidBo.java` `FlowNextNodeBo.java` `FlowSpelBo.java` `FlowTaskBo.java` `FlowTerminationBo.java` `FlowTimerTriggerBo.java` `FlowUrgeTaskBo.java` `FlowVariableBo.java` `StartProcessBo.java` `TaskOperationBo.java` `TestLeaveBo.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/domain/context/` | 审批与流程 · 流程启动、办理、任务操作和实例删除跨步骤共享的上下文。 | `CompleteTaskContext.java` `InstanceDeleteContext.java` `StartProcessContext.java` `TaskOperationContext.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/domain/vo/` | 审批与流程 · 面向接口的响应视图、展示字段及导入导出结构。 | `ButtonPermissionVo.java` `FlowCategoryVo.java` `FlowCopyVo.java` `FlowDefinitionVo.java` `FlowEventWaitVo.java` `FlowHisTaskVo.java` `FlowInstanceVo.java` `FlowSpelVo.java` `FlowTaskVo.java` `NodeExtVo.java` `TestLeaveVo.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/dubbo/` | 审批与流程的远程服务实现。对应契约在 ruoyi-api-workflow，含 1 个 @DubboService 提供者。 | `RemoteWorkflowServiceImpl.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/event/` | 定义抄送、任务通知和结果消息事件。 | `WorkflowCopyEvent.java` `WorkflowResultMessageEvent.java` `WorkflowTaskMessageEvent.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/handler/` | 流程异常、状态和任务事件发布处理。WorkflowEventPublisher 当前主要记录消息事件。 | `FlowExceptionHandler.java` `FlowProcessEventHandler.java` `WorkflowEventPublisher.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/listener/` | 全局监听器接收流程引擎回调，另由监听器处理抄送、任务和结果通知。 | `WorkflowGlobalListener.java` `WorkflowSideEffectListener.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/liteflow/` | 审批与流程 · 流程操作节点实现。实际顺序由 resources/liteflow 的 EL 文件定义。 | — |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/liteflow/complete/` | 审批与流程 · 准备任务参数并完成当前审批节点。 | `CompleteExecuteComponent.java` `CompletePrepareComponent.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/liteflow/instance/` | 审批与流程 · 加载待删除实例、判断存在、发布事件并执行删除。 | `InstanceDeleteEventComponent.java` `InstanceDeleteExecuteComponent.java` `InstanceDeleteExistsComponent.java` `InstanceDeleteLoadComponent.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/liteflow/operation/` | 审批与流程 · 解析任务操作、加载节点、执行并按需通知。 | `TaskOpExecuteComponent.java` `TaskOpLoadComponent.java` `TaskOpNeedNotifyComponent.java` `TaskOpNotifyComponent.java` `TaskOpPrepareComponent.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/liteflow/start/` | 审批与流程 · 启动前校验和准备、判断是否已有实例、续提交或执行新启动。 | `StartExecuteComponent.java` `StartExistsComponent.java` `StartPrepareInstanceComponent.java` `StartPrepareRequestComponent.java` `StartResumeComponent.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/mapper/` | 审批与流程 · MyBatis 数据访问接口，查看默认方法、查询构造器和配套 XML。 | `FlwCategoryMapper.java` `FlwHisTaskMapper.java` `FlwInstanceBizExtMapper.java` `FlwInstanceMapper.java` `FlwSpelMapper.java` `FlwTaskMapper.java` `FlwUserMapper.java` `TestLeaveMapper.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/rule/` | 审批与流程 · 流程表达式规则组件。 | `SpelRuleComponent.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/service/` | 审批与流程 · 本地业务接口或通用服务门面。 | `IFlwCategoryService.java` `IFlwCommonService.java` `IFlwDefinitionService.java` `IFlwEventWaitService.java` `IFlwInstanceService.java` `IFlwNodeExtService.java` `IFlwSpelService.java` `IFlwTaskService.java` `ITestLeaveService.java` `WorkflowService.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/java/org/dromara/workflow/service/impl/` | 审批与流程 · 执行业务规则、组织查询和写入，按方法声明处理事务。 | `CategoryNameTranslationImpl.java` `FlwCategoryServiceImpl.java` `FlwChartExtServiceImpl.java` `FlwCommonServiceImpl.java` `FlwDefinitionServiceImpl.java` `FlwEventWaitServiceImpl.java` `FlwInstanceServiceImpl.java` `FlwNodeExtServiceImpl.java` `FlwSpelServiceImpl.java` `FlwTaskAssigneeServiceImpl.java` `FlwTaskServiceImpl.java` `TestLeaveServiceImpl.java` `WorkflowServiceImpl.java` |
| `ruoyi-modules/ruoyi-workflow/src/main/resources/` | 审批与流程的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-plus.xml` |
| `ruoyi-modules/ruoyi-workflow/src/main/resources/liteflow/` | task-chain.el.xml 定义启动、完成、任务操作链。instance-chain.el.xml 定义删除链。 | `instance-chain.el.xml` `task-chain.el.xml` |
| `ruoyi-modules/ruoyi-workflow/src/main/resources/mapper/` | Mapper XML 资源根目录，按子模块分包。部分文件只保留命名空间。 | `package-info.md` |
| `ruoyi-modules/ruoyi-workflow/src/main/resources/mapper/workflow/` | 审批与流程的 MyBatis XML。未看到显式 CRUD 语句，优先查 Java Mapper 和 Service 中的查询构造。 | `FlwCategoryMapper.xml` `FlwHisTaskMapper.xml` `FlwInstanceBizExtMapper.xml` `FlwInstanceMapper.xml` `FlwSpelMapper.xml` `FlwTaskMapper.xml` `FlwUserMapper.xml` `TestLeaveMapper.xml` |
| `ruoyi-modules/ruoyi-workflow/src/test/` | 审批与流程的测试源码根，测试类不随主程序运行。 | — |
| `ruoyi-modules/ruoyi-workflow/src/test/java/` | 审批与流程的 Java 测试源码。 | — |
| `ruoyi-modules/ruoyi-workflow/src/test/java/org/` | 审批与流程测试包 org。下钻到子包查看测试用例。 | — |
| `ruoyi-modules/ruoyi-workflow/src/test/java/org/dromara/` | 审批与流程测试包 org.dromara。下钻到子包查看测试用例。 | — |
| `ruoyi-modules/ruoyi-workflow/src/test/java/org/dromara/workflow/` | 审批与流程测试包 org.dromara.workflow。下钻到子包查看测试用例。 | — |
| `ruoyi-modules/ruoyi-workflow/src/test/java/org/dromara/workflow/demo/` | 审批与流程测试包 org.dromara.workflow.demo。测试主题包括 DemoTimerInspectHandler。 | `DemoTimerInspectHandlerTest.java` |
| `ruoyi-modules/ruoyi-workflow/src/test/java/org/dromara/workflow/service/` | 审批与流程测试包 org.dromara.workflow.service。下钻到子包查看测试用例。 | — |
| `ruoyi-modules/ruoyi-workflow/src/test/java/org/dromara/workflow/service/impl/` | 审批与流程测试包 org.dromara.workflow.service.impl。测试主题包括 FlwChartExtServiceImpl、FlwDefinitionServiceImpl、FlwEventWaitServiceImpl、FlwInstanceProgress、WorkflowServiceImplEvent。 | `FlwChartExtServiceImplTest.java` `FlwDefinitionServiceImplTest.java` `FlwEventWaitServiceImplTest.java` `FlwInstanceProgressTest.java` `WorkflowServiceImplEventTest.java` |

#### ruoyi-visual　运维控制台

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-visual/` | 运维控制台。聚合监控、调度和 AI 管理端。三个子模块各自有 Spring Boot 入口。 | `pom.xml` |
| `ruoyi-visual/ruoyi-monitor/src/` | 应用监控的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/` | AI 管理服务的源码根，隔离主程序与测试代码。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/` | 任务调度中心的源码根，隔离主程序与测试代码。 | — |

#### ruoyi-monitor　应用监控

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-visual/ruoyi-monitor/` | 应用监控。Spring Boot Admin 服务端，从注册中心发现应用，提供监控界面、告警通知及 Prometheus 服务发现端点。 | `Dockerfile` `pom.xml` |
| `ruoyi-visual/ruoyi-monitor/src/main/` | 应用监控的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-visual/ruoyi-monitor/src/main/java/` | 应用监控的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-visual/ruoyi-monitor/src/main/java/org/` | 应用监控的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-visual/ruoyi-monitor/src/main/java/org/dromara/` | 应用监控的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-visual/ruoyi-monitor/src/main/java/org/dromara/modules/` | 应用监控所属的共享包命名空间 org.dromara.modules。 | — |
| `ruoyi-visual/ruoyi-monitor/src/main/java/org/dromara/modules/monitor/` | 应用监控的顶层包。从 RuoYiMonitorApplication.java 启动，子包按职责划分。 | `RuoYiMonitorApplication.java` |
| `ruoyi-visual/ruoyi-monitor/src/main/java/org/dromara/modules/monitor/config/` | 应用监控 · 配置类、自动装配与组件注册。 | `WebSecurityConfigurer.java` |
| `ruoyi-visual/ruoyi-monitor/src/main/java/org/dromara/modules/monitor/controller/` | 应用监控 HTTP 入口，对应 1 个控制器。Prometheus 的服务发现与告警请求入口。 | `PrometheusController.java` |
| `ruoyi-visual/ruoyi-monitor/src/main/java/org/dromara/modules/monitor/notifier/` | 应用监控 · Spring Boot Admin 状态变更通知扩展。 | `CustomNotifier.java` |
| `ruoyi-visual/ruoyi-monitor/src/main/resources/` | 应用监控的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-common.xml` `logback-plus.xml` |

#### ruoyi-snailai-server　AI 管理服务

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-visual/ruoyi-snailai-server/` | AI 管理服务。引入 Snail AI starter，负责管理、模型及智能体等平台能力。Web 路径 /snail-ai，gRPC 端口 18888，管理数据保存在 ry-ai。 | `Dockerfile` `pom.xml` |
| `ruoyi-visual/ruoyi-snailai-server/src/main/` | AI 管理服务的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/` | AI 管理服务的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/com/` | AI 管理服务涉及的第三方包路径，核查同包名的项目适配实现。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/com/aizuda/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/com/aizuda/snail/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda.snail。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/com/aizuda/snail/ai/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda.snail.ai。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/com/aizuda/snail/ai/starter/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda.snail.ai.starter。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/com/aizuda/snail/ai/starter/filter/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda.snail.ai.starter.filter。 | `ActuatorAuthFilter.java` `SecurityConfig.java` |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/org/` | AI 管理服务的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/org/dromara/` | AI 管理服务的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-visual/ruoyi-snailai-server/src/main/java/org/dromara/snailai/` | AI 管理服务的顶层包。从 SnailAiServerApplication.java 启动，子包按职责划分。 | `SnailAiServerApplication.java` |
| `ruoyi-visual/ruoyi-snailai-server/src/main/resources/` | AI 管理服务的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-plus.xml` |

#### ruoyi-snailjob-server　任务调度中心

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `ruoyi-visual/ruoyi-snailjob-server/` | 任务调度中心。引入 SnailJob Server starter，承载控制台、调度、重试、执行记录和工作流任务管理。Web 路径 /snail-job，服务端通信端口 17888。 | `Dockerfile` `pom.xml` |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/` | 任务调度中心的交付内容，按 Java 代码和类路径资源组织。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/` | 任务调度中心的生产 Java 源码，从此处起按包名查找类。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/com/` | 任务调度中心涉及的第三方包路径，核查同包名的项目适配实现。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/com/aizuda/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/com/aizuda/snailjob/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda.snailjob。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/com/aizuda/snailjob/server/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda.snailjob.server。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/com/aizuda/snailjob/server/starter/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda.snailjob.server.starter。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/com/aizuda/snailjob/server/starter/config/` | 管理端 Actuator 认证与安全配置。项目中的适配代码使用第三方包路径 com.aizuda.snailjob.server.starter.config。 | `ActuatorAuthFilter.java` `SecurityConfig.java` |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/org/` | 任务调度中心的 Java 命名空间 org，下级目录对应具体模块。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/org/dromara/` | 任务调度中心的 Java 命名空间 org.dromara，下级目录对应具体模块。 | — |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/java/org/dromara/snailjob/` | 任务调度中心的顶层包。从 SnailJobServerApplication.java 启动，子包按职责划分。 | `SnailJobServerApplication.java` |
| `ruoyi-visual/ruoyi-snailjob-server/src/main/resources/` | 任务调度中心的应用配置和日志资源。application.yml 声明端口、服务名、环境及 Nacos 导入项。 | `application.yml` `banner.txt` `logback-common.xml` `logback-plus.xml` |

### White-WMS-Frontend

#### 前端工程文件

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `./` | Vue 单页应用工程。index.html 引导应用，package.json 管理脚本和依赖，环境文件、锁文件及 TypeScript、Vite、UnoCSS、格式化和检查配置在此。 | `.editorconfig` `.env.development` `.env.production` `.gitignore` `.oxfmtrc.json` `.oxlintrc.json` `LICENSE` `README.md` `index.html` `package.json` `pnpm-lock.yaml` `pnpm-workspace.yaml` `tsconfig.json` `uno.config.ts` `vite.config.ts` |
| `.claude/` | 开发助手的项目规则和分工说明，不参与应用运行。 | — |
| `.claude/agents/` | 按开发任务划分的编程指导文件。 | `frontend-api-types.md` `frontend-crud-coding.md` `frontend-crud-page.md` `frontend-page-enhancement.md` |
| `.codex/` | 项目内维护的开发约定和参考资料。 | — |
| `.codex/skills/` | 按任务组织开发规范、入口与参考文档。 | — |
| `.codex/skills/frontend-crud-coding/` | 编码约定入口及配套参考资料。 | `SKILL.md` |
| `.codex/skills/frontend-crud-coding/agents/` | 开发助手的入口描述与界面元数据。 | `openai.yaml` |
| `.codex/skills/frontend-crud-coding/references/` | 编码示例与项目约定参考资料。 | `examples.md` `frontend.md` |

#### gen

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `gen/` | 前端独立保存的 FreeMarker 模板副本，便于参照 API、类型、标准列表和树表写法。后端运行时读取其自身 fm/vue。 | `api.ts.ftl` `index-tree.vue.ftl` `index.vue.ftl` `types.ts.ftl` |

#### public

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `public/` | 直接作为站点资源提供的 favicon 与旧浏览器提示页。 | `favicon.ico` `ie.html` |

#### src

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/` | 应用源码。main.ts 挂载 App.vue，permission.ts 注册导航守卫，settings.ts 管理默认设置，animate.ts 定义动画相关选项。 | `App.vue` `animate.ts` `main.ts` `permission.ts` `settings.ts` |

#### src/api

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/api/` | 封装请求及类型。login.ts 覆盖认证与用户信息，menu.ts 取动态菜单，types.ts 提供公共请求响应类型。 | `login.ts` `menu.ts` `types.ts` |
| `src/api/ai/` | 统一导出智能体接口和 TS 类型。 | `index.ts` |
| `src/api/ai/agent/` | 注册当前 AI 用户后嵌入聊天界面。封装 /snail-ai/user/register 相关调用，关联 SnailAiController。 | `index.ts` `types.ts` |
| `src/api/demo/` | 单表和树表样例的前端请求分组。 | — |
| `src/api/demo/demo/` | 普通分页 CRUD、导入导出示例。封装 /demo/demo 相关调用，关联 TestDemoController。 | `index.ts` `types.ts` |
| `src/api/demo/tree/` | 层级数据与树形表格示例。封装 /demo/tree 相关调用，关联 TestTreeController。 | `index.ts` `types.ts` |
| `src/api/monitor/` | 运行数据、日志与在线用户的前端请求分组。 | — |
| `src/api/monitor/cache/` | Redis 运行信息与缓存监控。封装 /monitor/cache 相关调用，关联 CacheController。 | `index.ts` `types.ts` |
| `src/api/monitor/logininfo/` | 登录日志查询、清理和解锁。封装 /monitor/loginInfo 相关调用，关联 SysLoginInfoController。 | `index.ts` `types.ts` |
| `src/api/monitor/online/` | 在线会话、设备查询与下线。封装 /monitor/online 相关调用，关联 SysUserOnlineController。 | `index.ts` `types.ts` |
| `src/api/monitor/operlog/` | 操作审计列表和详情弹窗。封装 /monitor/operlog 相关调用，关联 SysOperlogController。 | `index.ts` `types.ts` |
| `src/api/system/` | 身份、组织、权限和平台配置的前端请求分组。 | — |
| `src/api/system/client/` | 客户端、授权方式及访问条件。封装 /system/client 相关调用，关联 SysClientController。 | `index.ts` `types.ts` |
| `src/api/system/config/` | 系统参数维护和按键名查询。封装 /system/config 相关调用，关联 SysConfigController。 | `index.ts` `types.ts` |
| `src/api/system/dept/` | 部门树和组织结构维护。封装 /system/dept 相关调用，关联 SysDeptController。 | `index.ts` `types.ts` |
| `src/api/system/dict/` | 将字典类型与字典条目分成两个 API 目录。 | — |
| `src/api/system/dict/data/` | 字典条目、标签和值。封装 /system/dict/data 相关调用，关联 SysDictDataController。 | `index.ts` `types.ts` |
| `src/api/system/dict/type/` | 字典类型管理及刷新缓存。封装 /system/dict/type 相关调用，关联 SysDictTypeController。 | `index.ts` `types.ts` |
| `src/api/system/menu/` | 菜单树、页面组件和按钮权限。封装 /system/menu 相关调用，关联 SysMenuController。 | `index.ts` `types.ts` |
| `src/api/system/message/` | 系统、公告、工作流消息盒子。封装 /resource/message/box 相关调用，关联 SysMessageController。 | `index.ts` `types.ts` |
| `src/api/system/notice/` | 公告编辑和发布。封装 /system/notice 相关调用，关联 SysNoticeController。 | `index.ts` `types.ts` |
| `src/api/system/oss/` | 对象存储文件列表、上传与删除。封装 /resource/oss 相关调用，关联 SysOssController。 | `index.ts` `types.ts` |
| `src/api/system/ossConfig/` | 存储服务参数和默认配置。封装 /resource/oss/config 相关调用，关联 SysOssConfigController。 | `index.ts` `types.ts` |
| `src/api/system/post/` | 岗位信息与按部门筛选。封装 /system/post 相关调用，关联 SysPostController。 | `index.ts` `types.ts` |
| `src/api/system/role/` | 角色、菜单与部门权限、授权用户。封装 /system/role 相关调用，关联 SysRoleController。 | `index.ts` `types.ts` |
| `src/api/system/social/` | 第三方授权、解绑和绑定列表。封装 /auth/binding、/auth/unlock、/system/social 相关调用，关联 TokenController、SysSocialController。 | `auth.ts` |
| `src/api/system/user/` | 用户管理、详情、分配角色、导入导出。封装 /system/user 相关调用，关联 SysUserController、SysProfileController。 | `index.ts` `types.ts` |
| `src/api/tool/` | 代码生成和开发工具的前端请求分组。 | — |
| `src/api/tool/gen/` | 导入数据库表、编辑配置、同步和预览代码。封装 /tool/gen 相关调用，关联 GenController。 | `index.ts` `types.ts` |
| `src/api/workflow/` | 流程设计、实例和审批任务的前端请求分组。 | — |
| `src/api/workflow/category/` | 流程分类树维护。封装 /workflow/category 相关调用，关联 FlwCategoryController。 | `index.ts` `types.ts` |
| `src/api/workflow/definition/` | 定义导入、设计、复制、发布和启停。封装 /workflow/definition 相关调用，关联 FlwDefinitionController。 | `index.ts` `types.ts` |
| `src/api/workflow/instance/` | 运行及历史实例、变量、撤回与作废。封装 /workflow/instance 相关调用，关联 FlwInstanceController。 | `index.ts` `types.ts` |
| `src/api/workflow/leave/` | 请假单列表、表单和提交审批。封装 /workflow/leave 相关调用，关联 TestLeaveController。 | `index.ts` `types.ts` |
| `src/api/workflow/spel/` | 维护流程可用的 SpEL 表达式。封装 /workflow/spel 相关调用，关联 FlwSpelController。 | `index.ts` `types.ts` |
| `src/api/workflow/task/` | 我的待办、已办、抄送、我发起的及全部待办。封装 /workflow/task、/workflow/instance 相关调用，关联 FlwTaskController、FlwInstanceController。 | `index.ts` `types.ts` |
| `src/api/workflow/timer/` | 事件等待列表、汇总、恢复及定时触发。封装 /workflow/eventWait 相关调用，关联 FlwEventWaitController。 | `index.ts` `types.ts` |
| `src/api/workflow/workflowCommon/` | 路由跳转辅助方法，将业务 ID、实例 ID、任务 ID 和页面类型传给业务表单。 | `index.ts` `types.ts` |

#### src/assets

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/assets/` | 参与 Vite 打包的样式、图片、图标等资源。 | — |
| `src/assets/401_images/` | 无权限页面插图。 | `401.gif` |
| `src/assets/404_images/` | 未找到页面的主体和云层图片。 | `404.png` `404_cloud.png` |
| `src/assets/icons/` | SVG 图标资源入口。 | — |
| `src/assets/icons/svg/` | 本地图标源文件，交由对应 Vite 插件处理并由 SvgIcon 使用。 | `404.svg` `bug.svg` `build.svg` `button.svg` `caret-back.svg` `caret-forward.svg` `cascader.svg` `category.svg` `chart.svg` `checkbox.svg` `clipboard.svg` `code.svg` `color.svg` `company.svg` `component.svg` `dashboard.svg` `date-range.svg` `date.svg` `dict.svg` `documentation.svg` `download.svg` `drag.svg` `druid.svg` `edit.svg` `education.svg` `email.svg` `example.svg` `excel.svg` `exit-fullscreen.svg` `eye-open.svg` `eye.svg` `finish.svg` `form.svg` `fullscreen.svg` `gitee.svg` `github.svg` `guide.svg` `icon.svg` `input.svg` `international.svg` `job.svg` `language.svg` `link.svg` `list.svg` `lock.svg` `log.svg` `logininfo.svg` `maxkey.svg` `message.svg` `model.svg` `money.svg` `monitor.svg` `my-copy.svg` `my-task.svg` `nested.svg` `number.svg` `online.svg` `password.svg` `pdf.svg` `people.svg` `peoples.svg` `phone.svg` `post.svg` `process-definition.svg` `qq.svg` `question.svg` `radio.svg` `rate.svg` `redis-list.svg` `redis.svg` `row.svg` `search.svg` `select.svg` `server.svg` `shopping.svg` `size.svg` `skill.svg` `slider.svg` `star.svg` `swagger.svg` `switch.svg` `system.svg` `tab.svg` `table.svg` `textarea.svg` `theme.svg` `time-range.svg` `time.svg` `tool.svg` `topiam.svg` `tree-table.svg` `tree.svg` `upload.svg` `user.svg` `validCode.svg` `waiting.svg` `wechat.svg` `workflow.svg` `zip.svg` |
| `src/assets/images/` | 登录背景、头像与明暗主题图片。 | `dark.svg` `light.svg` `login-background.jpg` `profile.jpg` |
| `src/assets/logo/` | 站点标志图片。 | `logo.png` |
| `src/assets/styles/` | 全局 SCSS 入口、变量、混入与过渡动画。 | `index.scss` `mixin.scss` `transition.scss` `variables.module.scss` |
| `src/assets/styles/base/` | 文档和页面基础样式。 | `_document.scss` |
| `src/assets/styles/components/` | 页面容器、搜索表单、选择弹窗、卡片与表格工具条等复用样式。 | `_card-shell.scss` `_legacy-utilities.scss` `_misc.scss` `_page-shell.scss` `_query-form.scss` `_search-panel.scss` `_selector-dialog.scss` `_table-toolbar.scss` `_theme-helpers.scss` |
| `src/assets/styles/layout/` | 页面背景、布局容器和侧边栏样式。 | `_surface.scss` |
| `src/assets/styles/layout/sidebar/` | 侧边栏展开收起、菜单、浮层和响应式规则。 | `_collapsed.scss` `_menu.scss` `_popper.scss` `_responsive.scss` `_shell.scss` |
| `src/assets/styles/tokens/` | 明暗主题变量、Sass 变量及样式导出。 | `_exports.scss` `_sass-vars.scss` `_theme-dark.scss` `_theme.scss` |
| `src/assets/styles/vendors/` | 第三方 UI 组件的样式适配。 | — |
| `src/assets/styles/vendors/element-plus/` | Element Plus 表格、表单、弹窗、导航、提示等组件的主题覆盖。 | `_card.scss` `_dialog.scss` `_dropdown.scss` `_element-tokens.scss` `_feedback.scss` `_form.scss` `_index.scss` `_misc.scss` `_navigation.scss` `_overrides.scss` `_popper.scss` `_shell.scss` `_table.scss` |

#### src/components

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/components/` | 多个页面共用的 Vue 组件，按组件目录隔离。 | — |
| `src/components/Breadcrumb/` | 显示当前路由层级的面包屑。 | `index.vue` |
| `src/components/DictTag/` | 把字典值渲染为标签及对应样式。 | `index.vue` |
| `src/components/Editor/` | 富文本编辑器，适用于公告正文等内容。 | `index.vue` |
| `src/components/FileUpload/` | 通用文件选择、上传与移除。 | `index.vue` |
| `src/components/Hamburger/` | 切换侧边栏的展开状态。 | `index.vue` |
| `src/components/IconSelect/` | 展示和选择本地 SVG 图标。 | `index.vue` `requireIcons.ts` |
| `src/components/ImagePreview/` | 图片缩略图及大图预览。 | `index.vue` |
| `src/components/ImageUpload/` | 图片选择、上传、预览及移除。 | `index.vue` |
| `src/components/LangSelect/` | 切换界面语言。 | `index.vue` |
| `src/components/Pagination/` | 分页控件，同步页号和每页数量。 | `index.vue` |
| `src/components/ParentView/` | 嵌套路由的占位父视图。 | `index.vue` |
| `src/components/Process/` | 审批按钮、审批记录、流程图、流程干预、提交确认、消息类型与用户名展示。 | `MessageType.vue` `UserNameDisplay.vue` `approvalButton.vue` `approvalRecord.vue` `flowChart.vue` `flowChartImg.vue` `processMeddle.vue` `submitVerify.vue` |
| `src/components/RightToolbar/` | 搜索开关、刷新和表格列显隐操作。 | `index.vue` |
| `src/components/RoleSelect/` | 角色选择弹窗。 | `index.vue` |
| `src/components/RuoYiDoc/` | 文档入口组件。 | `index.vue` |
| `src/components/RuoYiGit/` | 代码仓库入口组件。 | `index.vue` |
| `src/components/Screenfull/` | 切换浏览器全屏。 | `index.vue` |
| `src/components/SizeSelect/` | 调整组件尺寸偏好。 | `index.vue` |
| `src/components/SvgIcon/` | 按名称渲染 SVG 图标。 | `index.vue` |
| `src/components/TopNav/` | 顶部导航菜单。 | `index.vue` |
| `src/components/TreePanel/` | 可复用的层级树面板。 | `index.vue` |
| `src/components/UserSelect/` | 人员选择组件，供选人及流程办理等场景复用。 | `index.vue` |
| `src/components/iFrame/` | 通用 iframe 容器，用于控制台等嵌入页面。 | `index.vue` |

#### src/directive

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/directive/` | 注册自定义 Vue 指令。 | `index.ts` |
| `src/directive/common/` | 复制文本到剪贴板的通用指令。 | `copyText.ts` |
| `src/directive/permission/` | 检查角色和权限并控制元素可见性，服务端仍需独立鉴权。 | `index.ts` |

#### src/enums

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/enums/` | 语言、菜单、导航、响应码和侧栏主题枚举。 | `LanguageEnum.ts` `MenuTypeEnum.ts` `NavTypeEnum.ts` `RespEnum.ts` `SideThemeEnum.ts` |

#### src/hooks

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/hooks/` | 组合式函数，将表格、弹窗、加载和搜索等交互从页面中抽取。 | — |
| `src/hooks/async/` | 管理异步操作期间的 loading 状态。 | `useLoading.ts` |
| `src/hooks/dialog/` | 普通弹窗和表单弹窗的显隐、标题和状态。 | `useDialogState.ts` `useFormDialog.ts` |
| `src/hooks/form/` | 日期范围映射、搜索重置和搜索面板切换。 | `useDateRangeQuery.ts` `useSearchReset.ts` `useSearchToggle.ts` |
| `src/hooks/table/` | 表格高度自适应、多选与排序查询。 | `useFullHeightTable.ts` `useTableSelection.ts` `useTableSortQuery.ts` |
| `src/hooks/tree/` | 树面板折叠和树形表格展开控制。 | `useTreeCollapsed.ts` `useTreeTableExpand.ts` |

#### src/lang

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/lang/` | Vue I18n 初始化和中英文词条。 | `en_US.ts` `index.ts` `zh_CN.ts` |

#### src/layout

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/layout/` | 登录后的应用框架，组合导航与主视图，并初始化消息盒子和实时连接。 | `index.vue` |
| `src/layout/components/` | AppMain 与 Navbar 等布局组件及统一导出。 | `AppMain.vue` `Navbar.vue` `index.ts` |
| `src/layout/components/IframeToggle/` | 按标签页维护嵌入页面的显示状态，组装查询参数。 | `index.vue` |
| `src/layout/components/InnerLink/` | 在应用布局里显示内嵌外部链接。 | `index.vue` |
| `src/layout/components/Settings/` | 布局与主题设置面板。 | `index.vue` |
| `src/layout/components/Sidebar/` | 侧栏 Logo、链接及递归菜单项。 | `Link.vue` `Logo.vue` `SidebarItem.vue` `index.vue` |
| `src/layout/components/SocialCallback/` | 第三方登录或账号绑定回调页。 | `index.vue` |
| `src/layout/components/TagsView/` | 多标签历史、切换、滚动和关闭。 | `ScrollPane.vue` `index.vue` |
| `src/layout/components/TopBar/` | 顶部工具区与全局搜索。 | `index.vue` `search.vue` |
| `src/layout/components/notice/` | 消息下拉、分类浏览和已读交互。 | `index.vue` |

#### src/plugins

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/plugins/` | 权限判断、缓存、下载、弹窗、标签页和 SVG 等插件入口。 | `auth.ts` `cache.ts` `download.ts` `index.ts` `modal.ts` `svgicon.ts` `tab.ts` |

#### src/router

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/router/` | Vue Router 的 History 路由、登录和错误页面、个人中心等本地入口。 | `index.ts` |

#### src/store

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/store/` | 创建 Pinia 并导出全局状态容器。 | `index.ts` |
| `src/store/modules/` | app 管布局，dict 缓存字典，notice 管消息，permission 管菜单和路由，settings 管偏好，tagsView 管页签，user 管登录与用户资料。 | `app.ts` `dict.ts` `notice.ts` `permission.ts` `settings.ts` `tagsView.ts` `user.ts` |

#### src/types

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/types/` | Axios、Vue 模块、Element Plus、路由、环境变量与全局 TypeScript 类型扩展。 | `axios.d.ts` `element.d.ts` `env.d.ts` `global.d.ts` `module.d.ts` `router.d.ts` |

#### src/utils

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/utils/` | request.ts 统一请求，auth.ts 维护令牌，push.ts 管推送，push-message.ts 与 message-read.ts 处理展示与已读。另含字典、权限、加密、校验、主题和文件工具。 | `api-types.ts` `auth.ts` `createCustomNameComponent.tsx` `crypto.ts` `dict.ts` `dynamicTitle.ts` `errorCode.ts` `i18n.ts` `index.ts` `jsencrypt.ts` `message-read.ts` `ossContent.ts` `permission.ts` `propTypes.ts` `push-message.ts` `push.ts` `request.ts` `ruoyi.ts` `sanitize.ts` `save.ts` `scroll-to.ts` `theme.ts` `validate.ts` |

#### src/views

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `src/views/` | 按业务划分的页面，根下有首页、登录和注册页。动态菜单的组件标识与此目录相对路径匹配。 | `index.vue` `login.vue` `register.vue` |
| `src/views/ai/` | AI 聊天与身份对接的界面分组。 | — |
| `src/views/ai/chat/` | 注册当前 AI 用户后嵌入聊天界面页面。对接 src/api/ai/agent，网关路径 /snail-ai/user/register。 | `index.vue` |
| `src/views/demo/` | 单表和树表样例的界面分组。 | — |
| `src/views/demo/demo/` | 普通分页 CRUD、导入导出示例页面。对接 src/api/demo/demo，网关路径 /demo/demo。 | `index.vue` |
| `src/views/demo/tree/` | 层级数据与树形表格示例页面。对接 src/api/demo/tree，网关路径 /demo/tree。 | `index.vue` |
| `src/views/error/` | 401 无权限与 404 未找到页面。 | `401.vue` `404.vue` |
| `src/views/monitor/` | 运行数据、日志与在线用户的界面分组。 | — |
| `src/views/monitor/admin/` | 通过环境变量嵌入 Spring Boot Admin，和初始化菜单中的外链配置需分开核对。 | `index.vue` |
| `src/views/monitor/cache/` | Redis 运行信息与缓存监控页面。对接 src/api/monitor/cache，网关路径 /monitor/cache。 | `index.vue` |
| `src/views/monitor/logininfo/` | 登录日志查询、清理和解锁页面。对接 src/api/monitor/logininfo，网关路径 /monitor/loginInfo。 | `index.vue` |
| `src/views/monitor/online/` | 在线会话、设备查询与下线页面。对接 src/api/monitor/online，网关路径 /monitor/online。 | `index.vue` |
| `src/views/monitor/operlog/` | 操作审计列表和详情弹窗页面。对接 src/api/monitor/operlog，网关路径 /monitor/operlog。 | `index.vue` `operInfoDialog.vue` |
| `src/views/monitor/snailai/` | 通过 iframe 打开 Snail AI 管理控制台。 | `index.vue` |
| `src/views/monitor/snailjob/` | 通过 iframe 打开 SnailJob 调度控制台。 | `index.vue` |
| `src/views/redirect/` | 中转重定向页面，可配合刷新标签页。 | `index.vue` |
| `src/views/system/` | 身份、组织、权限和平台配置的界面分组。 | — |
| `src/views/system/client/` | 客户端、授权方式及访问条件页面。对接 src/api/system/client，网关路径 /system/client。 | `index.vue` |
| `src/views/system/config/` | 系统参数维护和按键名查询页面。对接 src/api/system/config，网关路径 /system/config。 | `index.vue` |
| `src/views/system/dept/` | 部门树和组织结构维护页面。对接 src/api/system/dept，网关路径 /system/dept。 | `index.vue` |
| `src/views/system/dict/` | 左侧字典类型与字典条目管理共用的页面。请求拆在 api/system/dict/type 和 data。 | `index.vue` |
| `src/views/system/menu/` | 菜单树、页面组件和按钮权限页面。对接 src/api/system/menu，网关路径 /system/menu。 | `index.vue` |
| `src/views/system/notice/` | 公告编辑和发布页面。对接 src/api/system/notice，网关路径 /system/notice。 | `index.vue` |
| `src/views/system/oss/` | 文件管理 index.vue 与存储配置 config.vue 共用目录。API 拆在 system/oss、system/ossConfig，均访问资源服务。 | `config.vue` `index.vue` |
| `src/views/system/post/` | 岗位信息与按部门筛选页面。对接 src/api/system/post，网关路径 /system/post。 | `index.vue` |
| `src/views/system/role/` | 角色、菜单与部门权限、授权用户页面。对接 src/api/system/role，网关路径 /system/role。 | `authUser.vue` `index.vue` `selectUser.vue` |
| `src/views/system/user/` | 用户管理、详情、分配角色、导入导出页面。对接 src/api/system/user，网关路径 /system/user。 | `authRole.vue` `index.vue` `view.vue` |
| `src/views/system/user/profile/` | 个人资料、头像、密码、第三方绑定及在线设备。读取用户、社交和在线用户接口。 | `index.vue` `onlineDevice.vue` `resetPwd.vue` `thirdParty.vue` `userAvatar.vue` `userInfo.vue` |
| `src/views/tool/` | 代码生成和开发工具的界面分组。 | — |
| `src/views/tool/gen/` | 导入数据库表、编辑配置、同步和预览代码页面。对接 src/api/tool/gen，网关路径 /tool/gen。 | `basicInfoForm.vue` `editTable.vue` `genInfoForm.vue` `importTable.vue` `index.vue` |
| `src/views/workflow/` | 流程设计、实例和审批任务的界面分组。 | — |
| `src/views/workflow/category/` | 流程分类树维护页面。对接 src/api/workflow/category，网关路径 /workflow/category。 | `index.vue` |
| `src/views/workflow/leave/` | 请假单列表、表单和提交审批页面。对接 src/api/workflow/leave，网关路径 /workflow/leave。 | `index.vue` `leaveEdit.vue` |
| `src/views/workflow/processDefinition/` | 定义导入、设计、复制、发布和启停页面。对接 src/api/workflow/definition，网关路径 /workflow/definition。 design.vue 内嵌 /warm-flow-ui/index.html。 | `design.vue` `index.vue` |
| `src/views/workflow/processInstance/` | 运行及历史实例、变量、撤回与作废页面。对接 src/api/workflow/instance，网关路径 /workflow/instance。 | `index.vue` |
| `src/views/workflow/spel/` | 维护流程可用的 SpEL 表达式页面。对接 src/api/workflow/spel，网关路径 /workflow/spel。 | `index.vue` |
| `src/views/workflow/task/` | 我的待办、已办、抄送、我发起的及全部待办页面。对接 src/api/workflow/task，网关路径 /workflow/task、/workflow/instance。 | `allTaskWaiting.vue` `myDocument.vue` `taskCopyList.vue` `taskFinish.vue` `taskWaiting.vue` |
| `src/views/workflow/timer/` | 事件等待列表、汇总、恢复及定时触发页面。对接 src/api/workflow/timer，网关路径 /workflow/eventWait。 | `index.vue` |

#### vite

| 目录（从仓库根起） | 职责 | 本层文件 |
| --- | --- | --- |
| `vite/` | Vite 配套构建插件，vite.config.ts 位于仓库根。 | — |
| `vite/plugins/` | 组合自动导入、组件注册、SVG 精灵、压缩、过渡检查、组件名扩展与 UnoCSS。 | `auto-import.ts` `check-transition.ts` `components.ts` `compression.ts` `index.ts` `setup-extend.ts` `svg-icon.ts` `unocss.ts` |

---

本地源码静态导读 · 后端 687d5955b · 前端 dfc9c62 · 端口和启用项以实际部署配置为准。未启动服务，未连接运行中的数据库或 Nacos。
