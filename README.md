# spring-batch-mariadb（CSV -> MariaDB）

## 功能概述
该工程使用 Spring Boot + Spring Batch，实现“**从类路径 `products.csv` 读取产品数据 -> 处理 -> 写入 MariaDB**”。

导入通过 REST API 触发：
- `POST /api/product/import`：启动 Batch Job
- `GET /api/product`：查询当前 `products` 表数据

覆盖/重置策略（避免重复累积）：
- 每次 Job 开始先执行 `clearStep()`：`productRepository.deleteAll()` 清空 `products`
- 再执行 `step1()`：读取 CSV、将 `name` 转成大写、写入库

## 架构图

```mermaid
flowchart LR
  A[HTTP Client] --> B[Controller<br/>POST /api/product/import]
  B --> C[ProductService<br/>importProducts()]
  C --> D[JobLauncher<br/>run(importProductsJob)]
  D --> E[Job<br/>importProductsJob]
  E --> F[Step<br/>clearStep（deleteAll）]
  E --> G[Step<br/>step1（chunk(10)）]
  G --> H[ItemReader<br/>FlatFileItemReader]
  H --> I[ClassPathResource<br/>products.csv]
  G --> J[ItemProcessor<br/>name -> UPPERCASE]
  G --> K[ItemWriter<br/>JpaItemWriter]
  K --> L[(MariaDB<br/>products 表)]
  E -.-> M[Spring Batch Metadata<br/>job/step execution 表]
```

## 数据流向（从接收命令到执行写库）

```mermaid
sequenceDiagram
  participant Client as Client
  participant Controller as Controller
  participant Service as ProductService
  participant Launcher as JobLauncher
  participant Job as importProductsJob
  participant ClearStep as clearStep
  participant Step1 as step1
  participant Reader as FlatFileItemReader
  participant Processor as ItemProcessor
  participant Writer as JpaItemWriter
  participant DB as MariaDB

  Client->>Controller: POST /api/product/import
  Controller->>Service: importProducts()
  Service->>Launcher: run(importProductsJob, jobParameters(startAt=now))
  Launcher->>Job: start
  Job->>ClearStep: tasklet deleteAll()
  Job->>Step1: chunk loop (chunk(10))
  Step1->>Reader: read CSV lines (skip header)
  Reader->>Step1: Product{name}
  Step1->>Processor: process Product
  Processor->>Step1: Product{name=UPPERCASE}
  Step1->>Writer: write chunk
  Writer->>DB: insert rows into products
```

## CSV 读取规则
CSV 文件位置：`src/main/resources/products.csv`

读取方式（`BatchConfig#itemReader()`）：
- 跳过表头：`reader.setLinesToSkip(1)`
- 分隔符：使用默认的 delimited tokenizer（当前 CSV 仅一列 `name`）
- 仅映射字段：`tokenizer.setNames("name")`

示例（`products.csv` 第一列）：
- `Laptop` -> 入库时变成 `LAPTOP`

## API 使用
上下文路径：`server.servlet.context-path=/api`

- 查询产品：
  - `GET http://localhost:8181/api/product`
- 导入 CSV：
  - `POST http://localhost:8181/api/product/import`

## 本地启动与验证
1. 确保 MariaDB 可用（配置见 `src/main/resources/application.properties`）
2. 启动应用（Gradle/Spring Boot）
3. 触发导入：
   - `POST /api/product/import`
4. 验证是否写入：
   - `GET /api/product`

另外提供了一个集成测试脚本（从导入到校验）：
- `info/test-csv-flow.ps1`

## K8s 环境变量配置思路
`application.properties` 已改为“环境变量可覆盖 + 本地默认值兜底”的写法：
- `server.port=${SERVER_PORT:8181}`
- `spring.datasource.url=${SPRING_DATASOURCE_URL:...}`
- `spring.datasource.username=${SPRING_DATASOURCE_USERNAME:root}`
- `spring.datasource.password=${SPRING_DATASOURCE_PASSWORD:...}`

部署到 K8s 时，只需在 Pod 的 `env` 里配置这些同名环境变量即可覆盖默认值。

## 进一步阅读
- 导入/写库流程文档：`info/csv-extraction-runbook.md`

