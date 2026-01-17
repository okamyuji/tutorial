# 第5章：本番運用を見据えた設計パターン

## この章で学ぶこと

### Before（開始前）

- コードの再利用ができない
- チーム開発での状態管理が分からない
- CI/CDへの組み込み方が分からない
- セキュリティ強化の方法が分からない

### After（完了後）

- Terraformコードをモジュール化できる
- S3とDynamoDBでリモート状態管理できる
- GitHub Actionsでパイプラインを構築できる
- セキュリティとコストの最適化ができる

**所要時間**: 約2〜3時間  
**概算コスト**: 約$0.01〜0.10/日（S3、DynamoDB PAY_PER_REQUESTは少量利用でほぼ無料）  
**terraform apply実行時間**: 設定内容により異なる

**重要**: この章は概念と設計パターンが中心です。実際のリソース作成は最小限に抑えられます。

---

## 5.1 Terraformモジュール化

### 5.1.1 モジュールの設計原則

モジュールは、再利用可能なTerraformコードの単位です。適切にモジュール化することで、コードの保守性と再利用性が向上します。

モジュール設計の基本原則は以下の通りです。

- 単一責任の原則：1つのモジュールは1つの責務を持つ
- 疎結合：モジュール間の依存関係を最小限にする
- 高い凝集性：関連する機能をまとめる
- 明確なインターフェース：入力と出力を明確に定義する

### 5.1.2 ディレクトリ構成のベストプラクティス

本番運用を考慮したディレクトリ構成の例です。

```shell
terraform/
├── environments/
│   ├── development/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── terraform.tfvars
│   ├── staging/
│   │   └── ...
│   └── production/
│       └── ...
├── modules/
│   ├── vpc/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── ecs/
│   │   └── ...
│   └── eks/
│       └── ...
└── shared/
    ├── backend.tf
    └── provider.tf
```

### 5.1.3 モジュールの入出力設計

VPCモジュールの例を見てみましょう。

```hcl
# modules/vpc/variables.tf
variable "name" {
  description = "VPCの名前"
  type        = string
}

variable "cidr_block" {
  description = "VPCのCIDRブロック"
  type        = string
}

variable "availability_zones" {
  description = "使用するアベイラビリティゾーン"
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "パブリックサブネットのCIDRブロック"
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "プライベートサブネットのCIDRブロック"
  type        = list(string)
}

# modules/vpc/outputs.tf
output "vpc_id" {
  description = "VPCのID"
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "パブリックサブネットのIDリスト"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "プライベートサブネットのIDリスト"
  value       = aws_subnet.private[*].id
}
```

モジュールの使用例です。

```hcl
# environments/production/main.tf
module "vpc" {
  source = "../../modules/vpc"

  name               = "production-vpc"
  cidr_block         = "10.0.0.0/16"
  availability_zones = ["ap-northeast-1a", "ap-northeast-1c"]
  public_subnet_cidrs  = ["10.0.1.0/24", "10.0.2.0/24"]
  private_subnet_cidrs = ["10.0.10.0/24", "10.0.11.0/24"]
}
```

### 5.1.4 公開モジュールの活用（terraform-aws-modules）

公開されている高品質なモジュールを活用することで、開発時間を短縮できます。

```hcl
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.0.0"  # ⚠️ 重要: バージョンを固定すること（破壊的変更を防ぐ）

  name = "production-vpc"
  cidr = "10.0.0.0/16"

  azs             = ["ap-northeast-1a", "ap-northeast-1c"]
  private_subnets = ["10.0.1.0/24", "10.0.2.0/24"]
  public_subnets  = ["10.0.101.0/24", "10.0.102.0/24"]

  enable_nat_gateway = true
  enable_vpn_gateway = false

  tags = {
    Environment = "production"
  }
}
```

## 5.2 リモート状態管理

### 5.2.1 S3バックエンドの設定

チーム開発では、状態ファイルをリモートで管理する必要があります。

#### 状態ファイルのバックアップ戦略

S3のバージョニングを有効化することで、状態ファイルの変更履歴が保存されます。
誤った変更や破損から復旧できるため、
必ず有効化してください。

まず、S3バケットを作成します。

```hcl
resource "aws_s3_bucket" "terraform_state" {
  bucket = "my-terraform-state-bucket"

  tags = {
    Name = "Terraform State Bucket"
  }
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  versioning_configuration {
    status = "Enabled"
  }}
}

resource "aws_s3_bucket_server_side_encryption_configuration" \
  "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
```

バックエンド設定を追加します。

```hcl
terraform {
  backend "s3" {
    bucket         = "my-terraform-state-bucket"
    key            = "production/terraform.tfstate"
    region         = "ap-northeast-1"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}
```

### 5.2.2 DynamoDBによる状態ロック

複数人が同時にterraform applyを実行しないように、状態ロックを設定します。

```hcl
resource "aws_dynamodb_table" "terraform_state_lock" {
  name           = "terraform-state-lock"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  tags = {
    Name = "Terraform State Lock Table"
  }
}
```

### 5.2.3 環境別の状態ファイル分離

環境ごとに異なるkeyを使用して状態ファイルを分離します。

```hcl
# environments/development/backend.tf
terraform {
  backend "s3" {
    bucket         = "my-terraform-state-bucket"
    key            = "development/terraform.tfstate"
    region         = "ap-northeast-1"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}

# environments/production/backend.tf
terraform {
  backend "s3" {
    bucket         = "my-terraform-state-bucket"
    key            = "production/terraform.tfstate"
    region         = "ap-northeast-1"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}
```

## 5.3 環境分離戦略

### 5.3.1 Workspacesの活用

Workspacesを使用すると、同じコードで複数の環境を管理できます。

```bash
# ワークスペースの作成
terraform workspace new development
terraform workspace new production

# ワークスペースの切り替え
terraform workspace select development

# 現在のワークスペース確認
terraform workspace show
```

コード内でワークスペース名を参照できます。

```hcl
locals {
  environment = terraform.workspace
}

resource "aws_ecs_cluster" "main" {
  name = "cluster-${local.environment}"
}
```

### 5.3.2 ディレクトリ分離パターン

環境ごとに完全に独立したディレクトリを作成する方法もあります。

この方法は、環境ごとに異なる設定が必要な場合に適しています。変更の影響範囲が明確で、環境間の依存関係がありません。

### 5.3.3 tfvarsによる環境切り替え

変数ファイルを使用して環境を切り替える方法です。

```hcl
# development.tfvars
environment     = "development"
instance_count  = 1
instance_type   = "t3.small"

# production.tfvars
environment     = "production"
instance_count  = 3
instance_type   = "t3.large"
```

適用時に変数ファイルを指定します。

```bash
terraform apply -var-file="development.tfvars"
terraform apply -var-file="production.tfvars"
```

## 5.4 CI/CDパイプライン統合

### 5.4.1 GitHub Actionsでの自動化

GitHub Actionsを使用してTerraformを自動化します。

```yaml
# .github/workflows/terraform.yml
name: Terraform

on:
  push:
    branches:
      - main
  pull_request:
    branches:
      - main

# ⚠️ セキュリティ推奨: OIDC認証を使用（アクセスキー不要）
permissions:
  id-token: write
  contents: read
  pull-requests: write

jobs:
  terraform:
    runs-on: ubuntu-latest

    steps:
      - name: Checkout
        uses: actions/checkout@v3

      # OIDC認証でAWS認証（推奨方法）
      - name: Configure AWS credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::123456789012:role/GitHubActionsRole
          aws-region: ap-northeast-1

      - name: Setup Terraform
        uses: hashicorp/setup-terraform@v2
        with:
          terraform_version: 1.6.0

      - name: Terraform Init
        run: terraform init

      - name: Terraform Format
        run: terraform fmt -check

      - name: Terraform Validate
        run: terraform validate

      - name: Terraform Plan
        run: terraform plan
        # OIDC認証を使用するため、アクセスキーの環境変数は不要
```

#### セキュリティのベストプラクティス

GitHub ActionsではOIDC（OpenID Connect）認証を使用することを
強く推奨します。これにより：

- アクセスキーをシークレットに保存する必要がない
- 一時的な認証情報が自動的に発行される
- アクセスキーの漏洩リスクがゼロになる

従来の方法（アクセスキーを使用）は学習目的のみで使用し、
本番環境では使用しないでください。

```yaml
# 従来の方法（非推奨・学習目的のみ）
- name: Terraform Plan
  run: terraform plan
  env:
    AWS_ACCESS_KEY_ID: ${{ secrets.AWS_ACCESS_KEY_ID }}
    AWS_SECRET_ACCESS_KEY: ${{ secrets.AWS_SECRET_ACCESS_KEY }}
```

### 5.4.2 plan結果のプルリクエストコメント

Plan結果をプルリクエストにコメントする設定です。

```yaml
- name: Terraform Plan
  id: plan
  run: terraform plan -no-color
  continue-on-error: true

- name: Comment PR
  uses: actions/github-script@v6
  with:
    github-token: ${{ secrets.GITHUB_TOKEN }}
    script: |
      const output = `#### Terraform Plan
      \`\`\`
      ${{ steps.plan.outputs.stdout }}
      \`\`\`
      `;
      github.rest.issues.createComment({
        issue_number: context.issue.number,
        owner: context.repo.owner,
        repo: context.repo.repo,
        body: output
      })
```

### 5.4.3 承認フローの実装

本番環境への適用には手動承認を追加します。

```yaml
jobs:
  plan:
    runs-on: ubuntu-latest
    steps:
      - name: Terraform Plan
        run: terraform plan

  approve:
    needs: plan
    runs-on: ubuntu-latest
    environment: production
    steps:
      - name: Approval Required
        run: echo "Manual approval required"

  apply:
    needs: approve
    runs-on: ubuntu-latest
    steps:
      - name: Terraform Apply
        run: terraform apply -auto-approve
```

### 5.4.4 セキュリティスキャン（tfsec、checkov）

セキュリティスキャンをCI/CDに組み込みます。

```yaml
- name: Run tfsec
  uses: aquasecurity/tfsec-action@v1.0.0

- name: Run Checkov
  uses: bridgecrewio/checkov-action@v12
  with:
    directory: .
    framework: terraform
```

## 5.5 監視とオブザーバビリティ

### 5.5.1 CloudWatch Alarms/Dashboardの構築

ECSタスクのCPU使用率を監視するアラームを作成します。

```hcl
resource "aws_cloudwatch_metric_alarm" "ecs_cpu_high" {
  alarm_name          = "ecs-cpu-utilization-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "CPUUtilization"
  namespace           = "AWS/ECS"
  period              = "300"
  statistic           = "Average"
  threshold           = "80"
  alarm_description   = "This metric monitors ECS CPU utilization"

  dimensions = {
    ClusterName = aws_ecs_cluster.main.name
    ServiceName = aws_ecs_service.app.name
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
}

resource "aws_sns_topic" "alerts" {
  name = "ecs-alerts"
}
```

### 5.5.2 Container Insightsの活用

Container Insightsを有効化すると、コンテナのメトリクスを詳細に確認できます。

```hcl
resource "aws_ecs_cluster" "main" {
  name = "my-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}
```

CloudWatch Dashboardでメトリクスを可視化します。

```hcl
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "ECS-Dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric"
        properties = {
          metrics = [
            ["AWS/ECS", "CPUUtilization", { stat = "Average" }],
            [".", "MemoryUtilization", { stat = "Average" }]
          ]
          period = 300
          region = "ap-northeast-1"
          title  = "ECS Metrics"
        }
      }
    ]
  })
}
```

### 5.5.3 X-Rayによる分散トレーシング

X-Rayを使用して、マイクロサービス間のリクエストフローを追跡できます。

```hcl
resource "aws_iam_role_policy_attachment" "ecs_task_xray" {
  role       = aws_iam_role.ecs_task.name
  policy_arn = "arn:aws:iam::aws:policy/AWSXRayDaemonWriteAccess"
}
```

タスク定義にX-Rayコンテナを追加します。

```json
{
  "name": "xray-daemon",
  "image": "amazon/aws-xray-daemon",
  "cpu": 32,
  "memoryReservation": 256,
  "portMappings": [
    {
      "containerPort": 2000,
      "protocol": "udp"
    }
  ]
}
```

## 5.6 セキュリティ強化

### 5.6.1 Secrets ManagerとParameter Store

機密情報をSecrets Managerで管理します。

```hcl
resource "aws_secretsmanager_secret" "db_password" {
  name = "production/db/password"
}

resource "aws_secretsmanager_secret_version" "db_password" {
  secret_id     = aws_secretsmanager_secret.db_password.id
  secret_string = var.db_password
}
```

ECSタスク定義で参照します。

```json
{
  "secrets": [
    {
      "name": "DB_PASSWORD",
      "valueFrom": "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:production/db/password"
    }
  ]
}
```

### 5.6.2 KMS暗号化の適用

KMSキーを作成して、S3やEBSを暗号化します。

```hcl
resource "aws_kms_key" "main" {
  description             = "KMS key for encryption"
  deletion_window_in_days = 10
  enable_key_rotation     = true
}

resource "aws_kms_alias" "main" {
  name          = "alias/main-key"
  target_key_id = aws_kms_key.main.key_id
}

resource "aws_s3_bucket_server_side_encryption_configuration" "main" {
  bucket = aws_s3_bucket.main.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.main.arn
    }
  }
}
```

### 5.6.3 VPCエンドポイントの活用

VPCエンドポイントを使用すると、インターネットを経由せずにAWSサービスにアクセスできます。

```hcl
resource "aws_vpc_endpoint" "s3" {
  vpc_id       = aws_vpc.main.id
  service_name = "com.amazonaws.ap-northeast-1.s3"
  
  tags = {
    Name = "s3-endpoint"
  }
}

resource "aws_vpc_endpoint" "ecr_api" {
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.ap-northeast-1.ecr.api"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true
}
```

## 5.7 コスト最適化

### 5.7.1 Fargateスポットの活用

Fargateスポットを使用すると、最大70%のコスト削減が可能です。

```hcl
resource "aws_ecs_service" "app" {
  name            = "my-app"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = 2

  capacity_provider_strategy {
    capacity_provider = "FARGATE_SPOT"
    weight            = 1
    base              = 0
  }

  capacity_provider_strategy {
    capacity_provider = "FARGATE"
    weight            = 1
    base              = 1
  }
}
```

### 5.7.2 EKS Karpenterによる自動スケーリング

Karpenterは、EKSクラスターのノードを効率的に自動スケーリングします。

```hcl
resource "helm_release" "karpenter" {
  namespace        = "karpenter"
  create_namespace = true

  name       = "karpenter"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = "v0.31.0"

  values = [
    yamlencode({
      settings = {
        aws = {
          clusterName     = aws_eks_cluster.main.name
          clusterEndpoint = aws_eks_cluster.main.endpoint
        }
      }
    })
  ]
}
```

### 5.7.3 リソースタグ戦略

コスト管理のために、全てのリソースに適切なタグを付与します。

```hcl
locals {
  common_tags = {
    Environment = var.environment
    Project     = "my-project"
    ManagedBy   = "terraform"
    CostCenter  = "engineering"
  }
}

resource "aws_instance" "web" {
  ami           = "ami-0c55b159cbfafe1f0"
  instance_type = "t3.micro"

  tags = merge(
    local.common_tags,
    {
      Name = "web-server"
    }
  )
}
```

これで第5章の内容は完了です。復習問題で理解度を確認しましょう。

---

## 復習問題

問題1：Terraformの状態ファイルをチームで共有する際に推奨される保存先はどれですか。

A. ローカルファイルシステム
B. S3バケット
C. GitHubリポジトリ
D. DropBox

問題2：複数人が同時にterraform applyを実行しないようにするために使用するAWSサービスはどれですか。

A. CloudWatch
B. DynamoDB
C. RDS
D. SQS

問題3：GitHub ActionsでTerraformのセキュリティスキャンに使用できるツールはどれですか。

A. tfsec
B. terraform-scanner
C. aws-security
D. iac-validator

問題4：ECSタスクで機密情報を安全に管理するために推奨されるサービスはどれですか。

A. S3
B. Secrets Manager
C. CloudWatch
D. Route53

問題5：Fargateスポットを使用することで、最大何パーセントのコスト削減が期待できますか。

A. 30%
B. 50%
C. 70%
D. 90%

---

## 解説と模範解答

問題1：正解はB

Terraformの状態ファイルはS3バケットに保存することが推奨されます。S3はバージョニング、暗号化、アクセス制御をサポートしており、チーム開発に適しています。GitHubリポジトリに状態ファイルをコミットすることは、機密情報が含まれる可能性があるため避けるべきです。

問題2：正解はB

DynamoDBを使用して状態ロックを実装します。terraform applyを実行すると、DynamoDBにロックが作成され、他のユーザーが同時に実行できなくなります。作業が完了するとロックが解放されます。

問題3：正解はA

tfsecは、Terraformコードのセキュリティ問題を検出する静的解析ツールです。GitHub Actionsで簡単に統合でき、プルリクエスト時に自動的にスキャンを実行できます。checkovも同様に使用できます。

問題4：正解はB

Secrets Managerは、データベースパスワードやAPIキーなどの機密情報を安全に保存し、
ローテーションする機能を提供します。
ECSタスク定義でSecrets Managerの値を参照することで、
環境変数に直接記述することなく機密情報を使用できます。

問題5：正解はC

Fargateスポットを使用すると、オンデマンド価格と比較して最大70%の
コスト削減が可能です。
ただし、スポットインスタンスと同様に、AWSの都合で中断される可能性があるため、
ステートレスなワークロードや中断に対応できる
アプリケーションに適しています。

---

## 5.8 リソースの削除とクリーンアップ

### 5.8.1 リモートバックエンドを使用している場合の削除

リモートバックエンド（S3 + DynamoDB）を使用している場合、削除手順が通常と異なります。

#### 手順1：アプリケーションリソースの削除

まず、各環境のアプリケーションリソースを削除します。

```bash
# 開発環境の削除
cd environments/development
terraform destroy

# ステージング環境の削除
cd ../staging
terraform destroy

# 本番環境の削除（慎重に！）
cd ../production
terraform destroy
```

#### 手順2：リモートバックエンドの削除

すべての環境を削除した後、リモートバックエンド自体を削除します。

```bash
# バックエンド用のディレクトリに移動
cd ../../backend

# S3バケットのバージョニングされたオブジェクトを削除
aws s3api list-object-versions \
  --bucket terraform-state-bucket-unique-id \
  --output json \
  --query 'Versions[].{Key:Key,VersionId:VersionId}' | \
  jq -r '.[] | "--key \(.Key) --version-id \(.VersionId)"' | \
  xargs -n 3 aws s3api delete-object --bucket terraform-state-bucket-unique-id

# 削除マーカーも削除
aws s3api list-object-versions \
  --bucket terraform-state-bucket-unique-id \
  --output json \
  --query 'DeleteMarkers[].{Key:Key,VersionId:VersionId}' | \
  jq -r '.[] | "--key \(.Key) --version-id \(.VersionId)"' | \
  xargs -n 3 aws s3api delete-object --bucket terraform-state-bucket-unique-id

# Terraformでバックエンドリソースを削除
terraform destroy
```

⚠️ **重要**：S3バケットのバージョニングが有効な場合、すべてのバージョンを削除する必要があります。

### 5.8.2 モジュール化されたプロジェクトの削除

モジュールを使用している場合、依存関係に注意して削除します。

```bash
# 環境ごとのディレクトリで実行
cd environments/development

# 削除計画の確認
terraform plan -destroy

# 削除実行
terraform destroy

# モジュールキャッシュのクリーンアップ
rm -rf .terraform/
rm -f .terraform.lock.hcl
```

### 5.8.3 Workspaceを使用している場合の削除

Workspaceを使用している場合、各Workspaceのリソースを個別に削除します。

```bash
# 現在のWorkspace確認
terraform workspace list

# 各Workspaceのリソースを削除
terraform workspace select development
terraform destroy

terraform workspace select staging
terraform destroy

terraform workspace select production
terraform destroy

# defaultに戻る
terraform workspace select default

# Workspaceを削除
terraform workspace delete development
terraform workspace delete staging
terraform workspace delete production
```

### 5.8.4 CI/CDパイプラインの無効化

GitHub Actionsなどのパイプラインが設定されている場合、削除前に無効化します。

```bash
# .github/workflows/terraform.ymlを一時的に無効化
# または、ワークフローファイルを削除
rm .github/workflows/terraform.yml

# Gitにコミット
git add .github/workflows/
git commit -m "Disable Terraform CI/CD pipeline"
git push
```

### 5.8.5 削除確認スクリプト

すべてのリソースが削除されたか確認するスクリプトです。

```bash
#!/bin/bash
# cleanup-check.sh

REGION="ap-northeast-1"

echo "=== S3バケット確認 ==="
aws s3 ls | grep terraform-state && echo "✗ S3バケットが残っています" || echo "✓ S3バケット削除済み"

echo "=== DynamoDBテーブル確認 ==="
aws dynamodb list-tables --region $REGION | grep terraform-lock && echo "✗ DynamoDBテーブルが残っています" || echo "✓ DynamoDBテーブル削除済み"

echo "=== ECSクラスター確認 ==="
ECS_COUNT=$(aws ecs list-clusters --region $REGION --query "clusterArns | length(@)" --output text)
[ "$ECS_COUNT" = "0" ] && echo "✓ ECSクラスター削除済み" || echo "✗ ECSクラスターが $ECS_COUNT 個残っています"

echo "=== EKSクラスター確認 ==="
EKS_COUNT=$(aws eks list-clusters --region $REGION --query "clusters | length(@)" --output text)
[ "$EKS_COUNT" = "0" ] && echo "✓ EKSクラスター削除済み" || echo "✗ EKSクラスターが $EKS_COUNT 個残っています"

echo "=== ECRリポジトリ確認 ==="
ECR_COUNT=$(aws ecr describe-repositories --region $REGION --query "repositories | length(@)" --output text 2>/dev/null || echo "0")
[ "$ECR_COUNT" = "0" ] && echo "✓ ECRリポジトリ削除済み" || echo "✗ ECRリポジトリが $ECR_COUNT 個残っています"

echo "=== VPC確認 ==="
VPC_COUNT=$(aws ec2 describe-vpcs --region $REGION --filters "Name=tag:ManagedBy,Values=terraform" --query "Vpcs | length(@)" --output text)
[ "$VPC_COUNT" = "0" ] && echo "✓ VPC削除済み" || echo "✗ VPCが $VPC_COUNT 個残っています"

echo "=== NAT Gateway確認 ==="
NAT_COUNT=$(aws ec2 describe-nat-gateways --region $REGION --filter "Name=state,Values=available" --query "NatGateways | length(@)" --output text)
[ "$NAT_COUNT" = "0" ] && echo "✓ NAT Gateway削除済み" || echo "✗ NAT Gatewayが $NAT_COUNT 個残っています"

echo "=== ELB確認 ==="
ELB_COUNT=$(aws elbv2 describe-load-balancers --region $REGION --query "LoadBalancers | length(@)" --output text)
[ "$ELB_COUNT" = "0" ] && echo "✓ ELB削除済み" || echo "✗ ELBが $ELB_COUNT 個残っています"

echo "=== 完了 ==="
```

実行方法：

```bash
chmod +x cleanup-check.sh
./cleanup-check.sh
```

### 5.8.6 コスト確認

削除後、AWSコストエクスプローラーで課金が停止したことを確認します。

```bash
# 現在の月の推定コストを確認
aws ce get-cost-and-usage \
  --time-period Start=$(date -u +%Y-%m-01),End=$(date -u +%Y-%m-%d) \
  --granularity MONTHLY \
  --metrics UnblendedCost \
  --region us-east-1

# サービス別のコスト確認
aws ce get-cost-and-usage \
  --time-period Start=$(date -u +%Y-%m-01),End=$(date -u +%Y-%m-%d) \
  --granularity MONTHLY \
  --metrics UnblendedCost \
  --group-by Type=DIMENSION,Key=SERVICE \
  --region us-east-1
```

### 5.8.7 完全クリーンアップチェックリスト

削除漏れを防ぐためのチェックリストです。

- [ ] すべての環境（dev/staging/prod）のリソースを削除
- [ ] ECSサービスとタスクを停止・削除
- [ ] EKSクラスターとノードグループを削除
- [ ] Kubernetesリソース（Service、PVC、Ingress）を削除
- [ ] ECRリポジトリ内のイメージを削除
- [ ] NAT Gatewayを削除（高コストリソース）
- [ ] ELB/ALBを削除
- [ ] EBSボリュームを削除
- [ ] Elastic IPを解放
- [ ] VPCとサブネットを削除
- [ ] S3バケット（状態ファイル）を空にして削除
- [ ] DynamoDBテーブル（ロック）を削除
- [ ] CloudWatch Logsグループを削除
- [ ] IAMロールとポリシーを削除
- [ ] Secrets Managerのシークレットを削除
- [ ] Terraform状態ファイル（ローカル）を削除
- [ ] `.terraform/`ディレクトリを削除
- [ ] CI/CDパイプラインを無効化
- [ ] kubeconfigからクラスター情報を削除
- [ ] AWSコストエクスプローラーで課金停止を確認

### 5.8.8 削除後のベストプラクティス

#### 状態ファイルのバックアップ

削除前に状態ファイルをバックアップしておくことを推奨します。

```bash
# S3バックエンドの場合
aws s3 cp s3://terraform-state-bucket-unique-id/env/development/terraform.tfstate \
  ./backup/development-terraform.tfstate.$(date +%Y%m%d-%H%M%S)

# ローカルバックエンドの場合
cp terraform.tfstate backup/terraform.tfstate.$(date +%Y%m%d-%H%M%S)
```

#### 削除ログの保存

削除操作のログを保存しておきます。

```bash
# 削除実行時にログを記録
terraform destroy 2>&1 | tee destroy-$(date +%Y%m%d-%H%M%S).log

# 削除確認スクリプトの結果を保存
./cleanup-check.sh > cleanup-check-$(date +%Y%m%d-%H%M%S).log
```

#### ドキュメントの更新

削除後、プロジェクトのREADMEやドキュメントを更新します。

```markdown
## プロジェクトステータス

- **ステータス**: アーカイブ済み
- **削除日**: 2026-01-17
- **削除者**: yujiokamoto
- **理由**: チュートリアル完了
- **バックアップ**: `backup/` ディレクトリに状態ファイルを保存
```

---

## まとめ

第5章では以下の内容を学習しました。

- Terraformのモジュール化とディレクトリ構成
- リモートバックエンド（S3 + DynamoDB）の設定
- Workspaceによる環境分離
- GitHub ActionsでのCI/CDパイプライン構築
- セキュリティベストプラクティス
- コスト最適化戦略
- **リソースの削除とクリーンアップ手順**
- **削除確認とベストプラクティス**

---

## チュートリアル全体のまとめ

本チュートリアルでは、Terraformを使用してAWS上にコンテナ基盤を構築する方法を学習しました。

**第1章**：Terraformの基礎とVPC構築  
**第2章**：ECRによるコンテナレジストリ管理  
**第3章**：ECS Fargateでのコンテナ実行  
**第4章**：EKSによるKubernetesクラスター構築  
**第5章**：本番運用を見据えた設計パターン

### 次のステップ

チュートリアルを完了した後、以下のステップに進むことを推奨します。

1. **実践プロジェクトの構築**
   - 実際のアプリケーションをECS/EKSにデプロイ
   - CI/CDパイプラインの構築
   - モニタリングとロギングの設定

2. **高度なトピックの学習**
   - Service Meshの導入（AWS App Mesh、Istio）
   - GitOpsの実践（ArgoCD、Flux）
   - マルチリージョン構成
   - ディザスタリカバリ戦略

3. **認定資格の取得**
   - AWS Certified Solutions Architect
   - AWS Certified DevOps Engineer
   - HashiCorp Certified: Terraform Associate

4. **コミュニティへの参加**
   - Terraform公式フォーラム
   - AWS re:Post
   - GitHub Discussions

### 参考リソース

- [Terraform公式ドキュメント](https://www.terraform.io/docs)
- [AWS Provider公式ドキュメント](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [ECS Best Practices Guide](https://docs.aws.amazon.com/AmazonECS/latest/bestpracticesguide/)
- [EKS Best Practices Guide](https://aws.github.io/aws-eks-best-practices/)
- [Terraform Best Practices](https://www.terraform-best-practices.com/)

### フィードバック

チュートリアルに関するフィードバックや質問は、GitHubのIssueまたはDiscussionsでお待ちしています。

お疲れ様でした！
