## 工程 CSV 抽取与写库文档（Spring Batch）

### 1. 业务目标
该工程提供一个 Spring Batch Job：从类路径 `products.csv` 读取产品数据，经过简单处理后写入 MariaDB 的 `products` 表。

运行入口通过 REST 接口触发：`POST /api/product/import`。

---
### 2. CSV 抽取/处理/写入：完整链路

#### 2.1 “命令”从哪一层开始接收？
命令从 Web/API 层开始接收：
1. `Controller` 接收 HTTP 请求（`src/main/java/org/example/controller/Controller.java`）
   - `@PostMapping("/import")`，实际路径：`{server.servlet.context-path}/product/import`
   - 应用配置中 `server.servlet.context-path=/api`，因此完整路径为：`POST /api/product/import`
2. `Controller` 调用 `ProductService.importProducts()`
3. `ProductService` 通过 Spring Batch 的 `JobLauncher` 启动 Job：`importProductsJob`
   - 同时构造 `JobParameters`：`startAt=<当前时间戳>`（`System.currentTimeMillis()`）
   - 这样每次触发导入时 JobParameters 不同，能够避免“同一 Job 实例重复运行”的限制

相关代码位置：
- `Controller#importProducts()`：接收 HTTP 并调用服务层
- `ProductService#importProducts()`：构造 `JobParameters`，调用 `jobLauncher.run(...)`

---

#### 2.2 写入最终在哪一层执行？
“写入”发生在 Batch 的 ItemWriter 层（`BatchConfig` 配置的 `itemWriter()`）：
1. Spring Batch 执行 `Step`（`BatchConfig.step1()`）
2. 在 `Step` 的 chunk 流程中：
   - `ItemReader<Product>`：读取 CSV
   - `ItemProcessor<Product, Product>`：处理数据（把 `name` 转成大写）
   - `ItemWriter<Product>`：写入数据（`JpaItemWriter<Product>`）
3. `JpaItemWriter` 使用 Spring/JPA 的 `EntityManagerFactory` 落库到 `products` 表（由 `Product` 实体映射）

换句话说：
- 最终“写库执行器”：`BatchConfig#itemWriter()` 返回的 `JpaItemWriter`
- 触发写库的上游：`Step` 的 chunk 执行引擎

相关代码位置：
- `BatchConfig#importProductsJob()`：Job 定义与 Step 绑定
- `BatchConfig#step1()`：chunk(10) + reader/processor/writer 组装
- `BatchConfig#clearStep()`：每次导入前先清空 `products` 表（覆盖/重置策略）
- `BatchConfig#itemReader()`：`FlatFileItemReader` 从 `products.csv` 读取
- `BatchConfig#itemProcessor()`：upper-case 处理
- `BatchConfig#itemWriter()`：`JpaItemWriter` 落库

---

### 3. 数据流向架构图（Mermaid）

```mermaid
flowchart LR
  A[HTTP Client<br/>POST /api/product/import] --> B[Controller<br/>Controller#importProducts]
  B --> C[Service<br/>ProductService#importProducts]
  C --> D[Spring Batch<br/>JobLauncher#run(importProductsJob)]
  D --> E[Job<br/>importProductsJob]
  E --> F[Step<br/>step1 chunk(10)]

  F --> G[ItemReader<br/>FlatFileItemReader]
  G --> H[ClassPath Resource<br/>products.csv (skip header)]
  F --> I[ItemProcessor<br/>upper-case name]
  F --> J[ItemWriter<br/>JpaItemWriter]
  J --> K[JPA / EntityManagerFactory]
  K --> L[(MariaDB<br/>products 表)]

  F -.-> M[Spring Batch metadata tables<br/>(job/step execution)]
```

---
### 4. 关键实现细节（对运维/排障很重要）

#### 4.1 CSV 来源与解析规则
- CSV 位置：`src/main/resources/products.csv`（启动后从 ClassPath 读取）
- 读取器：`FlatFileItemReader<Product>`
- 跳过表头：`reader.setLinesToSkip(1)`
- 分隔解析：`DelimitedLineTokenizer`，并用 `BeanWrapperFieldSetMapper<Product>` 将字段映射到 `Product` 的 `name`
- CSV 示例第一行是 `name`，后续每行是产品名称（例如 `Laptop`、`Phone`）

#### 4.2 Chunk/事务边界
- chunk 大小：`chunk(10)`
- 含义：一次读取/处理/写入最多 10 条 `Product`，由 Spring Batch 在 chunk 级别管理事务边界。

#### 4.3 失败重试策略
- `faultTolerant()`
- `retry(Exception.class).retryLimit(3)`
- 即：chunk 内处理/写入抛出 `Exception` 时，会最多重试 3 次（具体重试行为由 Spring Batch 内部策略决定）。

#### 4.4 写库字段映射
- 实体：`Product`（`@Entity @Table(name="products")`）
- 字段：
  - `id`：`@Id @GeneratedValue(strategy = GenerationType.IDENTITY)`
  - `name`：普通字段
- 处理逻辑：`itemProcessor()` 中执行 `product.setName(product.getName().toUpperCase())`

---
### 5. 工程启动与运维

#### 5.1 启动方式
- 主启动类：`org.example.SpringBootDemoApplication`
- 本工程使用 Gradle + Spring Boot
- `info/HELPME.md` 给了推荐方式：
  - `Application run as debug`
  - 构建：`gradle build -x test` / `./gradlew build -x test`

---
#### 5.2 Web 接口与端口
`src/main/resources/application.properties`：
- `server.port=8181`
- `server.servlet.context-path=/api`

接口：
- `GET /api/product`：查询当前数据库中的产品列表（走 `ProductRepository.findAll()`）
- `POST /api/product/import`：触发 CSV 导入 Job（走 Spring Batch）

---
#### 5.3 MariaDB 与数据库配置
`application.properties` 中的数据库配置：
- URL：`jdbc:mariadb://localhost:3306/spring_demo?...`
- 用户名：`root`
- 密码：`password12@`
- 关键点：
  - `createDatabaseIfNotExist=true`：启动时如果库不存在会尝试创建（取决于 MariaDB 权限与驱动行为）
  - `spring.jpa.hibernate.ddl-auto=update`：JPA 会按模型更新 `products` 表结构

---
#### 5.4 Spring Batch 表初始化与 Job 自动启动策略
`application.properties` 中：
- `spring.batch.initialize-schema=always`
- `spring.batch.jdbc.initialize-schema=always`
- `spring.batch.job.enabled=false`

解释：
- 以上两个 `initialize-schema=always` 表示：Spring Batch 启动时会自动初始化 Batch 元数据表（用于记录 Job/Step 执行情况）。
- `spring.batch.job.enabled=false` 表示：Job 不会在应用启动时自动跑；需要像本工程一样由 `POST /api/product/import` 手动触发 `JobLauncher.run(...)`。

---
#### 5.5 日志输出位置与格式
`src/main/resources/slf4j-spring.xml`：
- 文件滚动输出目录：`./logs`
- 文件名：`spring-boot-logger.log`（按天+大小策略归档到 `./logs/archived/`）
- 同时会输出到 Console

---
### 6. 常见操作清单（建议）
1. 启动 MariaDB（本地 `localhost:3306`，库 `spring_demo`，账号 `root`）
2. 启动应用（确保端口 8181 未被占用）
3. `POST http://localhost:8181/api/product/import` 触发导入
4. 观察 `logs/spring-boot-logger.log` 中的 Job/Step 执行输出
5. `GET http://localhost:8181/api/product` 验证写入结果

