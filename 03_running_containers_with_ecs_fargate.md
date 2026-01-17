# 第3章：ECS Fargateでコンテナを動かす

## この章で学ぶこと

### Before（開始前）

- コンテナのオーケストレーションが分からない
- ロードバランサーとの連携方法が分からない
- 本番環境でコンテナを動かす方法が分からない

### After（完了後）

- ECS Fargateでコンテナをデプロイできる
- VPCとサブネット、セキュリティグループを設計できる
- ALBと連携したサービスを構築できる
- CloudWatch Logsでログを管理できる

**所要時間**: 約3〜4時間  
**概算コスト**: 約$2〜3/日（内訳: NAT Gateway $0.36/日、ALB $0.54/日、Fargate $1〜2/日）  
**terraform apply実行時間**: 約5〜10分（VPC、NAT Gateway、ALB、ECSサービスの起動含む）

**⚠️ コスト削減のヒント**  

- NATゲートウェイは高コスト（$0.045/時間）のため、実習後は必ず削除してください
- 開発環境ではNATゲートウェイを1つのAZのみに配置することも検討できます

---

## 3.1 ECSの概要

### 3.1.1 ECSのアーキテクチャ

Amazon Elastic Container Service（ECS）は、AWSが提供するフルマネージド型のコンテナオーケストレーションサービスです。Dockerコンテナを簡単にデプロイ、管理、スケールできます。

ECSの主要コンポーネントは以下の通りです。

- クラスター：コンテナを実行する論理的なグループ
- タスク定義：コンテナの設定テンプレート
- タスク：タスク定義から起動されたコンテナの実行単位
- サービス：タスクを継続的に実行し、管理する仕組み

### 3.1.2 EC2起動タイプとFargate起動タイプの比較

ECSには2つの起動タイプがあります。

EC2起動タイプは、自分でEC2インスタンスを管理する必要があります。インスタンスの選択、スケーリング、パッチ適用などの運用作業が発生します。一方で、インスタンスレベルでのカスタマイズが可能で、コスト最適化の余地があります。

Fargate起動タイプは、サーバーレスでコンテナを実行できます。インフラの管理が不要で、タスク単位でCPUとメモリを指定するだけで実行できます。運用負荷が低い反面、EC2起動タイプと比較してコストが高くなる傾向があります。

本章ではFargate起動タイプを使用します。

### 3.1.3 クラスター、タスク、サービスの関係

これらのコンポーネントの関係を理解することが重要です。

クラスターは複数のタスクを実行する環境です。タスク定義は、どのようなコンテナをどのように実行するかを定義したテンプレートです。タスクは、タスク定義に基づいて実際に起動されたコンテナの実行インスタンスです。

サービスは、指定した数のタスクを常に実行し続ける仕組みです。タスクが異常終了した場合、自動的に新しいタスクを起動して指定した数を維持します。

## 3.2 ネットワーク基盤の構築

### 3.2.1 VPCとサブネットの設計

ECSコンテナを実行するためのネットワーク基盤を構築します。

```hcl
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "ecs-vpc"
  }
}

resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.${count.index + 1}.0/24"
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name = "ecs-public-subnet-${count.index + 1}"
  }
}

resource "aws_subnet" "private" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.${count.index + 10}.0/24"
  availability_zone = data.aws_availability_zones.available.names[count.index]

  tags = {
    Name = "ecs-private-subnet-${count.index + 1}"
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}
```

### 3.2.2 セキュリティグループの設定

ECSタスクとALB用のセキュリティグループを作成します。

```hcl
resource "aws_security_group" "alb" {
  name        = "ecs-alb-sg"
  description = "Security group for ALB"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "ecs-alb-sg"
  }
}

resource "aws_security_group" "ecs_tasks" {
  name        = "ecs-tasks-sg"
  description = "Security group for ECS tasks"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "ecs-tasks-sg"
  }
}
```

### 3.2.3 NATゲートウェイとインターネットゲートウェイ

プライベートサブネットからインターネットへのアクセスを可能にします。

```hcl
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "ecs-igw"
  }
}

resource "aws_eip" "nat" {
  count  = 2
  domain = "vpc"

  tags = {
    Name = "ecs-nat-eip-${count.index + 1}"
  }
}

resource "aws_nat_gateway" "main" {
  count         = 2
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = {
    Name = "ecs-nat-${count.index + 1}"
  }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "ecs-public-rt"
  }
}

resource "aws_route_table" "private" {
  count  = 2
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main[count.index].id
  }

  tags = {
    Name = "ecs-private-rt-${count.index + 1}"
  }
}

resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[count.index].id
}
```

## 3.3 ECSクラスターの作成

### 3.3.1 クラスターリソースの定義

Fargateクラスターを作成します。

```hcl
resource "aws_ecs_cluster" "main" {
  name = "my-ecs-cluster"

  tags = {
    Name = "my-ecs-cluster"
  }
}
```

### 3.3.2 Container Insightsの有効化

Container Insightsを有効化すると、コンテナのメトリクスを詳細に監視できます。

```hcl
resource "aws_ecs_cluster" "main" {
  name = "my-ecs-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = {
    Name = "my-ecs-cluster"
  }
}
```

### 3.3.3 キャパシティプロバイダーの設定

Fargateのキャパシティプロバイダーを設定します。

```hcl
resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name = aws_ecs_cluster.main.name

  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    base              = 1
    weight            = 100
    capacity_provider = "FARGATE"
  }
}
```

## 3.4 タスク定義の作成

### 3.4.1 タスク定義の構造

タスク定義はJSON形式でコンテナの設定を記述します。

### 3.4.2 コンテナ定義（JSON）の記述

コンテナ定義をJSONファイルとして作成します。

```json
[
  {
    "name": "my-app",
    "image": "123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/my-app:latest",
    "cpu": 256,
    "memory": 512,
    "essential": true,
    "portMappings": [
      {
        "containerPort": 80,
        "protocol": "tcp"
      }
    ],
    "logConfiguration": {
      "logDriver": "awslogs",
      "options": {
        "awslogs-group": "/ecs/my-app",
        "awslogs-region": "ap-northeast-1",
        "awslogs-stream-prefix": "ecs"
      }
    }
  }
]
```

### 3.4.3 CPU/メモリの割り当て

Fargateでは、タスクレベルとコンテナレベルの両方でCPUとメモリを指定します。

```hcl
resource "aws_ecs_task_definition" "app" {
  family                   = "my-app"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_task_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  container_definitions = file("${path.module}/task-definition.json")
}
```

### 3.4.4 環境変数とシークレットの注入

環境変数を使用する場合は、コンテナ定義に追加します。

```json
{
  "name": "my-app",
  "environment": [
    {
      "name": "APP_ENV",
      "value": "production"
    }
  ],
  "secrets": [
    {
      "name": "DB_PASSWORD",
      "valueFrom": "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:db-password"
    }
  ]
}
```

### 3.4.5 タスク実行ロールとタスクロール

タスク実行ロールはECRやCloudWatch Logsへのアクセスに使用します。

```hcl
resource "aws_iam_role" "ecs_task_execution" {
  name = "ecs-task-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_task_execution" {
  role       = aws_iam_role.ecs_task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role" "ecs_task" {
  name = "ecs-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })
}
```

## 3.5 ECSサービスのデプロイ

### 3.5.1 サービスリソースの定義

ECSサービスを作成します。

```hcl
resource "aws_ecs_service" "app" {
  name            = "my-app-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = 2
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.private[*].id
    security_groups  = [aws_security_group.ecs_tasks.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.app.arn
    container_name   = "my-app"
    container_port   = 80
  }

  depends_on = [aws_lb_listener.app]
}
```

### 3.5.2 desired_countとデプロイ設定

desired_countは常に実行するタスク数を指定します。デプロイ設定でローリングアップデートの動作を制御できます。

```hcl
resource "aws_ecs_service" "app" {
  name            = "my-app-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = 2

  deployment_configuration {
    maximum_percent         = 200  # 最大200%まで一時的にタスクを増やせる
    minimum_healthy_percent = 100  # 常に100%の正常なタスクを維持
  }

  # デプロイメントサーキットブレーカー（推奨設定）
  deployment_circuit_breaker {
    enable   = true  # 有効化すると失敗したデプロイを自動検出
    rollback = true  # 失敗時に前のバージョンに自動ロールバック
  }
}
```

### 3.5.3 ネットワーク設定（awsvpc）

Fargateではawsvpcネットワークモードを使用する必要があります。

```hcl
network_configuration {
  subnets          = aws_subnet.private[*].id
  security_groups  = [aws_security_group.ecs_tasks.id]
  assign_public_ip = false
}
```

## 3.6 Application Load Balancerとの連携

### 3.6.1 ALBの作成

Application Load Balancerを作成します。

```hcl
resource "aws_lb" "main" {
  name               = "ecs-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  tags = {
    Name = "ecs-alb"
  }
}
```

### 3.6.2 ターゲットグループの設定

ターゲットグループを作成し、ヘルスチェックを設定します。

```hcl
resource "aws_lb_target_group" "app" {
  name        = "ecs-app-tg"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main.id
  target_type = "ip"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    interval            = 30
    matcher             = "200"
    path                = "/"
    port                = "traffic-port"
    protocol            = "HTTP"
    timeout             = 5
    unhealthy_threshold = 2
  }

  tags = {
    Name = "ecs-app-tg"
  }
}
```

### 3.6.3 リスナールールとヘルスチェック

ALBのリスナーを設定します。

```hcl
resource "aws_lb_listener" "app" {
  load_balancer_arn = aws_lb.main.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
```

### 3.6.4 ECSサービスとの接続

ECSサービスの定義でロードバランサーを指定します。

```hcl
load_balancer {
  target_group_arn = aws_lb_target_group.app.arn
  container_name   = "my-app"
  container_port   = 80
}
```

## 3.7 ログ設定

### 3.7.1 CloudWatch Logsグループの作成

ログを保存するロググループを作成します。

```hcl
resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/my-app"
  retention_in_days = 7

  tags = {
    Name = "my-app-logs"
  }
}
```

### 3.7.2 awslogsドライバーの設定

タスク定義のコンテナ定義でawslogsドライバーを設定します。

```json
{
  "logConfiguration": {
    "logDriver": "awslogs",
    "options": {
      "awslogs-group": "/ecs/my-app",
      "awslogs-region": "ap-northeast-1",
      "awslogs-stream-prefix": "ecs"
    }
  }
}
```

これで第3章の内容は完了です。次の章に進む前に、復習問題で理解度を確認しましょう。

---

## 復習問題

問題1：ECSの起動タイプで、サーバーレスでコンテナを実行できるのはどれですか。

A. EC2
B. Fargate
C. Lambda
D. EKS

問題2：Fargateで必須のネットワークモードはどれですか。

A. bridge
B. host
C. awsvpc
D. none

問題3：ECSサービスのdesired_countが2で、タスクが1つしか実行されていない場合、ECSはどのように動作しますか。

A. 何もしない
B. 新しいタスクを1つ起動する
C. 既存のタスクを削除する
D. エラーを出力する

問題4：タスク実行ロールが必要とする主な権限はどれですか。

A. S3へのアクセス
B. ECRとCloudWatch Logsへのアクセス
C. DynamoDBへのアクセス
D. Route53へのアクセス

問題5：ALBのターゲットグループでFargateタスクを使用する場合、target_typeに指定する値はどれですか。

A. instance
B. lambda
C. ip
D. alb

問題6：Container Insightsを有効化すると何ができますか。

A. コンテナの自動スケーリング
B. コンテナのメトリクス監視
C. コンテナの自動デプロイ
D. コンテナの暗号化

---

## 解説と模範解答

問題1：正解はB

Fargateはサーバーレスのコンテナ実行環境です。EC2インスタンスの管理が不要で、タスク単位でCPUとメモリを指定するだけでコンテナを実行できます。

問題2：正解はC

Fargateではawsvpcネットワークモードが必須です。各タスクに専用のENI（Elastic Network Interface）が割り当てられ、独自のプライベートIPアドレスを持ちます。

問題3：正解はB

ECSサービスはdesired_countで指定した数のタスクを常に維持しようとします。タスクが不足している場合は自動的に新しいタスクを起動します。

問題4：正解はB

タスク実行ロールは、ECRからイメージをプルし、CloudWatch Logsにログを送信するために必要な権限を持つ必要があります。AmazonECSTaskExecutionRolePolicyにこれらの権限が含まれています。

問題5：正解はC

Fargateタスクはawsvpcネットワークモードを使用するため、ターゲットグループのtarget_typeはipを指定します。各タスクが独自のIPアドレスを持つためです。

問題6：正解はB

Container Insightsを有効化すると、コンテナレベルのCPU、メモリ、ネットワークなどの詳細なメトリクスをCloudWatchで監視できます。パフォーマンスの問題を特定するのに役立ちます。

---

## 3.8 リソースの削除

### 3.8.1 削除前の準備と注意事項

ECS Fargateのリソースを削除する際は、依存関係に注意が必要です。特に以下のリソースは削除順序が重要です。

**削除順序の重要性**：

1. ECSサービス（実行中のタスクを停止）
2. ALBリスナーとターゲットグループ
3. ALB
4. ECSクラスター
5. NAT Gateway（高コストリソース）
6. Elastic IP
7. VPCとサブネット

⚠️ **コスト削減のための緊急対応**：
NAT Gatewayは時間課金（$0.045/時間）のため、すぐに削除したい場合は以下のコマンドで個別に削除できます。

```bash
# NAT Gatewayを先に削除
terraform destroy -target=aws_nat_gateway.main

# Elastic IPも削除
terraform destroy -target=aws_eip.nat
```

### 3.8.2 ECSサービスの削除

ECSサービスを削除すると、実行中のタスクも自動的に停止されます。

```bash
# サービスの状態確認
aws ecs describe-services \
  --cluster my-ecs-cluster \
  --services my-app-service \
  --region ap-northeast-1

# Terraformで削除
terraform destroy -target=aws_ecs_service.app

# または、AWS CLIで直接削除
aws ecs update-service \
  --cluster my-ecs-cluster \
  --service my-app-service \
  --desired-count 0 \
  --region ap-northeast-1

aws ecs delete-service \
  --cluster my-ecs-cluster \
  --service my-app-service \
  --force \
  --region ap-northeast-1
```

### 3.8.3 terraform destroyの実行

すべてのリソースを削除します。

```bash
# 削除されるリソースの確認
terraform plan -destroy

# リソースの削除実行
terraform destroy

# 確認プロンプトで "yes" を入力
```

**実行時間の目安**：

- NAT Gatewayの削除：約2〜3分
- ALBの削除：約2〜3分
- ECSサービスとタスクの停止：約1〜2分
- 合計：約5〜10分

### 3.8.4 削除時のよくあるエラーと対処法

#### エラー1：DependencyViolation（VPC削除時）

```text
Error: error deleting VPC: DependencyViolation: 
The vpc 'vpc-xxxxx' has dependencies and cannot be deleted.
```

**原因**：VPC内にENI（Elastic Network Interface）やセキュリティグループが残っている

**対処法**：

```bash
# ENIの確認と削除
aws ec2 describe-network-interfaces \
  --filters "Name=vpc-id,Values=vpc-xxxxx" \
  --region ap-northeast-1

# 手動でENIを削除
aws ec2 delete-network-interface \
  --network-interface-id eni-xxxxx \
  --region ap-northeast-1

# 再度terraform destroyを実行
terraform destroy
```

#### エラー2：ResourceInUseException（ALB削除時）

```text
Error: error deleting Application Load Balancer: 
ResourceInUseException: Load balancer is currently in use
```

**原因**：ALBがまだリスナーやターゲットグループに関連付けられている

**対処法**：

```bash
# ターゲットグループの登録解除を待つ（数分かかる場合あり）
# または、個別に削除
terraform destroy -target=aws_lb_listener.app
terraform destroy -target=aws_lb_target_group.app
terraform destroy -target=aws_lb.main
```

#### エラー3：NatGatewayInUse

```text
Error: error deleting NAT Gateway: 
NatGatewayInUse: NAT Gateway is currently in use
```

**原因**：ルートテーブルがまだNAT Gatewayを参照している

**対処法**：

```bash
# ルートテーブルの関連付けを先に削除
terraform destroy -target=aws_route_table_association.private
terraform destroy -target=aws_route_table.private

# その後NAT Gatewayを削除
terraform destroy -target=aws_nat_gateway.main
```

#### エラー4：TasksRunning（ECSサービス削除時）

```text
Error: error deleting ECS Service: 
InvalidParameterException: Cannot delete service with running tasks
```

**対処法**：

```bash
# サービスのdesired_countを0に設定
aws ecs update-service \
  --cluster my-ecs-cluster \
  --service my-app-service \
  --desired-count 0 \
  --region ap-northeast-1

# タスクの停止を待つ（1〜2分）
aws ecs list-tasks \
  --cluster my-ecs-cluster \
  --service-name my-app-service \
  --region ap-northeast-1

# タスクが0になったら削除
terraform destroy -target=aws_ecs_service.app
```

### 3.8.5 段階的な削除手順（推奨）

エラーを避けるため、以下の順序で段階的に削除することを推奨します。

```bash
# ステップ1：ECSサービスとタスクを停止
terraform destroy -target=aws_ecs_service.app
# 待機：約1〜2分

# ステップ2：ALB関連リソースを削除
terraform destroy -target=aws_lb_listener.app
terraform destroy -target=aws_lb_target_group.app
terraform destroy -target=aws_lb.main
# 待機：約2〜3分

# ステップ3：ECSクラスターを削除
terraform destroy -target=aws_ecs_cluster.main

# ステップ4：NAT Gateway（高コスト）を優先削除
terraform destroy -target=aws_nat_gateway.main
terraform destroy -target=aws_eip.nat
# 待機：約2〜3分

# ステップ5：残りのリソースを一括削除
terraform destroy
```

### 3.8.6 削除の確認

すべてのリソースが削除されたことを確認します。

```bash
# ECSクラスターの確認
aws ecs list-clusters --region ap-northeast-1

# ALBの確認
aws elbv2 describe-load-balancers --region ap-northeast-1

# NAT Gatewayの確認
aws ec2 describe-nat-gateways \
  --filter "Name=state,Values=available" \
  --region ap-northeast-1

# VPCの確認
aws ec2 describe-vpcs \
  --filters "Name=tag:Name,Values=ecs-vpc" \
  --region ap-northeast-1
```

すべてのコマンドで空の結果が返れば、削除成功です。

### 3.8.7 状態ファイルのクリーンアップ

すべてのリソースを削除した後、状態ファイルをクリーンアップします。

```bash
# Terraformの状態ファイルとディレクトリを削除
rm -rf .terraform/
rm -f terraform.tfstate
rm -f terraform.tfstate.backup
rm -f .terraform.lock.hcl
```

### 3.8.8 コスト削減のベストプラクティス

**日次コスト（概算）**：

- NAT Gateway（2つ）：約$2.16/日（$0.045/時間 × 24時間 × 2）
- ALB：約$0.54/日（$0.0225/時間 × 24時間）
- Fargate（2タスク）：約$1〜2/日
- **合計：約$3.7〜4.7/日**

**コスト削減のヒント**：

1. **毎日の作業終了時に削除**

```bash
# 作業終了時
terraform destroy

# 翌日、必要に応じて再作成
terraform apply
```

1. **開発環境ではNAT Gatewayを1つに**

```hcl
# NAT Gatewayを1つだけ作成（コスト半減）
resource "aws_nat_gateway" "main" {
  count         = 1  # 2から1に変更
  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.public[0].id
}

# すべてのプライベートサブネットで同じNAT Gatewayを使用
resource "aws_route_table" "private" {
  count  = 2
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main[0].id  # 同じNAT Gatewayを参照
  }
}
```

1. **Fargate Spotの活用**

```hcl
resource "aws_ecs_service" "app" {
  # ...
  capacity_provider_strategy {
    capacity_provider = "FARGATE_SPOT"
    weight            = 100
    base              = 0
  }
}
```

Fargate Spotは通常のFargateより約70%安価ですが、中断される可能性があります。開発環境では有効な選択肢です。

---

## まとめ

第3章では以下の内容を学習しました。

- ECSの概要とFargateの利点
- VPC、サブネット、セキュリティグループの設計
- NAT GatewayとInternet Gatewayの設定
- ECSクラスター、タスク定義、サービスの作成
- ALBとの連携とヘルスチェック
- CloudWatch Logsによるログ管理
- **リソースの削除方法とエラー対処**
- **コスト削減のベストプラクティス**

次の第4章では、EKSを使用してKubernetesクラスターを構築する方法を学習します。
