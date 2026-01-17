# 第2章：ECRでコンテナレジストリを構築する

## この章で学ぶこと

### Before（開始前）

- Dockerイメージをローカルにしか保存できない
- Docker Hubとの違いが分からない
- イメージの管理方法が分からない

### After（完了後）

- ECRリポジトリを作成できる
- ライフサイクルポリシーで古いイメージを自動削除できる
- イメージのセキュリティスキャンを設定できる
- 複数リポジトリを効率的に管理できる

**所要時間**: 約1〜2時間  
**概算コスト**: 約$0.01〜0.05/日（ECRストレージ500MB以内は無料、超過分は$0.10/GB/月）  
**terraform apply実行時間**: 約30秒〜1分

---

## 2.1 ECRの概要

### 2.1.1 ECRとは何か

Amazon Elastic Container Registry（ECR）は、AWSが提供するフルマネージド型のコンテナイメージレジストリサービスです。Dockerイメージを安全に保存、管理、デプロイできます。

ECRの主な特徴は以下の通りです。

- AWSサービスとの統合が容易
- IAMによるアクセス制御
- イメージの脆弱性スキャン機能
- 高可用性と耐久性

### 2.1.2 Docker Hubとの違い

Docker HubとECRの主な違いを確認します。

Docker Hubは無料プランでは公開リポジトリが無制限ですが、プライベートリポジトリは1つまでです。ECRは全てプライベートリポジトリであり、AWSアカウント内で完全に管理できます。

また、ECRはAWSサービスとの連携が標準で提供されているため、ECSやEKSとの統合が簡単です。

### 2.1.3 ECRの料金体系

ECRの料金は主に2つの要素で構成されます。

- ストレージ料金：保存しているイメージのサイズに応じて課金
- データ転送料金：イメージをプル（ダウンロード）する際のデータ転送量に応じて課金

無料枠として、月間500MBのストレージと500MBのデータ転送が提供されます。

## 2.2 ECRリポジトリの作成

### 2.2.1 基本的なリポジトリリソース定義

Terraformでシンプルなリポジトリを作成します。

```hcl
resource "aws_ecr_repository" "app" {
  name                 = "my-app"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = {
    Name        = "my-app"
    Environment = "development"
  }
}
```

### 2.2.2 イメージタグの可変性設定

image_tag_mutabilityは2つの値を設定できます。

- MUTABLE：同じタグ名で上書き可能（デフォルト）
- IMMUTABLE：同じタグ名での上書きを禁止

本番環境ではIMMUTABLEを推奨します。これにより、特定のタグが常に同じイメージを指すことが保証されます。

```hcl
resource "aws_ecr_repository" "production_app" {
  name                 = "production-app"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }
}
```

### 2.2.3 イメージスキャン設定

scan_on_pushをtrueに設定すると、イメージをプッシュした際に自動的に脆弱性スキャンが実行されます。スキャン結果はAWSコンソールで確認できます。

## 2.3 ライフサイクルポリシー

### 2.3.1 ライフサイクルポリシーの必要性

ECRにイメージを保存し続けると、ストレージコストが増加します。古いイメージや不要なイメージを自動的に削除するために、ライフサイクルポリシーを設定します。

### 2.3.2 ポリシールールの記述方法

ライフサイクルポリシーはJSON形式で記述します。Terraformではaws_ecr_lifecycle_policyリソースを使用します。

```hcl
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "最新10個のイメージを保持"
        selection = {
          tagStatus     = "tagged"
          tagPrefixList = ["v"]
          countType     = "imageCountMoreThan"
          countNumber   = 10
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}
```

### 2.3.3 古いイメージの自動削除設定

複数のルールを組み合わせることで、柔軟な管理が可能です。

```hcl
resource "aws_ecr_lifecycle_policy" "advanced" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "タグ付きイメージは最新10個を保持"
        selection = {
          tagStatus   = "tagged"
          countType   = "imageCountMoreThan"
          countNumber = 10
        }
        action = {
          type = "expire"
        }
      },
      {
        rulePriority = 2
        description  = "タグなしイメージは30日後に削除"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 30
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}
```

## 2.4 ECRへのアクセス制御

### 2.4.1 リポジトリポリシーの設定

リポジトリポリシーを使用して、特定のAWSサービスやユーザーにアクセス権限を付与します。

```hcl
resource "aws_ecr_repository_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowPull"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Action = [
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:BatchCheckLayerAvailability"
        ]
      }
    ]
  })
}
```

### 2.4.2 クロスアカウントアクセスの許可

別のAWSアカウントからのアクセスを許可する場合は、Principal部分を変更します。

```hcl
resource "aws_ecr_repository_policy" "cross_account" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCrossAccountPull"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::123456789012:root"
        }
        Action = [
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:BatchCheckLayerAvailability"
        ]
      }
    ]
  })
}
```

### 2.4.3 IAMロールとの連携

ECSタスクやEC2インスタンスからECRにアクセスする際は、IAMロールに適切なポリシーをアタッチします。

```hcl
resource "aws_iam_role_policy" "ecr_read" {
  name = "ecr-read-policy"
  role = aws_iam_role.ecs_task_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage"
        ]
        Resource = "*"
      }
    ]
  })
}
```

## 2.5 Dockerイメージのプッシュ

### 2.5.1 ECRへの認証方法

ECRにイメージをプッシュする前に、Docker CLIで認証を行います。

**重要**: ECRの認証トークンは12時間で期限切れになります。長時間作業する場合は再度ログインが必要です。

```bash
# ECRにログイン
aws ecr get-login-password --region ap-northeast-1 | \
  docker login --username AWS --password-stdin \
  123456789012.dkr.ecr.ap-northeast-1.amazonaws.com

# ログイン成功時の出力:
# Login Succeeded
```

### 2.5.2 イメージのタグ付けとプッシュ

ローカルのDockerイメージをECRにプッシュする手順です。

```bash
# イメージのビルド
docker build -t my-app:latest .

# ECR用にタグ付け
docker tag my-app:latest \
  123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/my-app:latest

# イメージをプッシュ
docker push \
  123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/my-app:latest
```

### 2.5.3 null_resourceを使った自動プッシュ

Terraformでイメージのビルドとプッシュを自動化できます。

```hcl
resource "null_resource" "docker_push" {
  triggers = {
    dockerfile_hash = filemd5("${path.module}/Dockerfile")
  }

  provisioner "local-exec" {
    command = <<-EOT
      aws ecr get-login-password --region ${var.region} | \
        docker login --username AWS --password-stdin \
        ${aws_ecr_repository.app.repository_url}
      
      docker build -t ${aws_ecr_repository.app.name}:latest .
      docker tag ${aws_ecr_repository.app.name}:latest \
        ${aws_ecr_repository.app.repository_url}:latest
      docker push ${aws_ecr_repository.app.repository_url}:latest
    EOT
  }

  depends_on = [aws_ecr_repository.app]
}
```

## 2.6 実践演習：マルチリポジトリ構成

### 2.6.1 for_eachを使った複数リポジトリ作成

複数のアプリケーションのリポジトリを効率的に作成します。

```hcl
variable "repositories" {
  type = map(object({
    scan_on_push         = bool
    image_tag_mutability = string
  }))
  default = {
    frontend = {
      scan_on_push         = true
      image_tag_mutability = "MUTABLE"
    }
    backend = {
      scan_on_push         = true
      image_tag_mutability = "IMMUTABLE"
    }
    worker = {
      scan_on_push         = false
      image_tag_mutability = "MUTABLE"
    }
  }
}

resource "aws_ecr_repository" "apps" {
  for_each = var.repositories

  name                 = each.key
  image_tag_mutability = each.value.image_tag_mutability

  image_scanning_configuration {
    scan_on_push = each.value.scan_on_push
  }

  tags = {
    Name = each.key
  }
}
```

### 2.6.2 共通タグの適用

全てのリポジトリに共通のタグを適用します。

```hcl
locals {
  common_tags = {
    Environment = "production"
    ManagedBy   = "terraform"
    Project     = "my-project"
  }
}

resource "aws_ecr_repository" "apps" {
  for_each = var.repositories

  name                 = each.key
  image_tag_mutability = each.value.image_tag_mutability

  image_scanning_configuration {
    scan_on_push = each.value.scan_on_push
  }

  tags = merge(
    local.common_tags,
    {
      Name = each.key
    }
  )
}
```

### 2.6.3 出力値の整理

作成したリポジトリの情報を出力します。

```hcl
output "repository_urls" {
  description = "ECRリポジトリのURL一覧"
  value = {
    for k, repo in aws_ecr_repository.apps : k => repo.repository_url
  }
}

output "repository_arns" {
  description = "ECRリポジトリのARN一覧"
  value = {
    for k, repo in aws_ecr_repository.apps : k => repo.arn
  }
}
```

これで第2章の内容は完了です。次の章に進む前に、復習問題で理解度を確認しましょう。

---

## 復習問題

問題1：ECRのイメージタグの可変性設定で、本番環境に推奨される設定はどれですか。

A. MUTABLE
B. IMMUTABLE
C. FLEXIBLE
D. LOCKED

問題2：ライフサイクルポリシーでタグなしイメージを30日後に削除する場合、countUnitに設定する値はどれですか。

A. hours
B. days
C. weeks
D. months

問題3：ECRにDockerイメージをプッシュする前に必要な操作はどれですか。

A. docker build
B. docker tag
C. docker login
D. docker pull

問題4：for_eachを使用して複数のECRリポジトリを作成する際、各リポジトリを識別するために使用するのはどれですか。

A. each.key
B. each.value
C. each.name
D. each.id

問題5：ECRリポジトリポリシーで、ECSタスクにイメージのプル権限を付与する際、Principalに指定するサービス名はどれですか。

A. ecs.amazonaws.com
B. ecs-tasks.amazonaws.com
C. ecr.amazonaws.com
D. ec2.amazonaws.com

---

## 解説と模範解答

問題1：正解はB

IMMUTABLEに設定すると、同じタグ名でイメージを上書きできなくなります。本番環境では特定のタグが常に同じイメージを指すことが重要なため、IMMUTABLEを推奨します。

問題2：正解はB

countUnitには時間単位を指定します。daysを指定することで、日数ベースでイメージの保持期間を管理できます。他にもhoursやmonthsなどの単位が使用可能です。

問題3：正解はC

ECRにイメージをプッシュする前に、docker loginコマンドで認証を行う必要があります。aws ecr get-login-passwordコマンドで取得した認証情報を使用してログインします。

問題4：正解はA

for_eachブロック内では、each.keyで現在処理中の要素のキー（マップのキー）にアクセスできます。each.valueは対応する値にアクセスするために使用します。

問題5：正解はB

ECSタスクがECRからイメージをプルする際は、Principalにecs-tasks.amazonaws.comを指定します。これによりECSタスク実行ロールにイメージの取得権限を付与できます。

---

## 2.7 リソースの削除

### 2.7.1 ECRリポジトリ内のイメージ削除

ECRリポジトリを削除する前に、リポジトリ内のイメージを削除する必要があります。イメージが残っている状態で`terraform destroy`を実行すると、エラーが発生します。

#### 方法1：AWS CLIでイメージを削除

```bash
# リポジトリ内のイメージ一覧を確認
aws ecr list-images --repository-name my-app --region ap-northeast-1

# すべてのイメージを削除
aws ecr batch-delete-image \
  --repository-name my-app \
  --image-ids "$(aws ecr list-images --repository-name my-app --query 'imageIds[*]' --output json)" \
  --region ap-northeast-1
```

#### 方法2：force_deleteオプションを使用

Terraformのリソース定義に`force_delete = true`を追加すると、イメージが残っていても強制的に削除できます。

```hcl
resource "aws_ecr_repository" "app" {
  name                 = "my-app"
  image_tag_mutability = "MUTABLE"
  force_delete         = true  # イメージが残っていても削除可能

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = {
    Name        = "my-app"
    Environment = "development"
  }
}
```

### 2.7.2 terraform destroyの実行

ECRリポジトリを削除します。

```bash
# 削除されるリソースの確認
terraform plan -destroy

# リソースの削除
terraform destroy

# 確認プロンプトで "yes" を入力
```

### 2.7.3 削除時のエラー対処

#### エラー1：RepositoryNotEmptyException

```text
Error: error deleting ECR repository: RepositoryNotEmptyException: 
The repository with name 'my-app' in registry with id '123456789012' 
cannot be deleted because it still contains images
```

**対処法**：

- 上記の方法1でイメージを手動削除してから再実行
- または、`force_delete = true`を設定してから再実行

#### エラー2：RepositoryPolicyNotFoundException

リポジトリポリシーが存在しない場合に発生することがあります。通常は無視して問題ありません。

```bash
# 特定のリソースのみ削除
terraform destroy -target=aws_ecr_repository_policy.app
terraform destroy
```

### 2.7.4 複数リポジトリの一括削除

for_eachで作成した複数のリポジトリを削除する場合も同様です。

```bash
# すべてのリポジトリのイメージを削除するスクリプト例
for repo in frontend backend worker; do
  echo "Deleting images in $repo..."
  aws ecr batch-delete-image \
    --repository-name $repo \
    --image-ids "$(aws ecr list-images --repository-name $repo --query 'imageIds[*]' --output json)" \
    --region ap-northeast-1 || true
done

# Terraformでリソース削除
terraform destroy
```

### 2.7.5 削除の確認

ECRリポジトリが削除されたことを確認します。

```bash
# リポジトリ一覧を確認
aws ecr describe-repositories --region ap-northeast-1

# 出力が空またはエラーであれば削除成功
# {
#     "repositories": []
# }
```

### 2.7.6 コスト削減のヒント

ECRのストレージコストを抑えるために、以下のベストプラクティスを推奨します。

- ライフサイクルポリシーで古いイメージを自動削除
- タグなしイメージは定期的に削除
- 開発環境では`force_delete = true`を設定して削除を簡単に

```hcl
# 開発環境用の設定例
resource "aws_ecr_repository" "dev" {
  name         = "dev-app"
  force_delete = true  # 開発環境では有効化推奨

  lifecycle {
    prevent_destroy = false  # 誤削除防止は無効
  }
}

# 本番環境用の設定例
resource "aws_ecr_repository" "prod" {
  name         = "prod-app"
  force_delete = false  # 本番環境では無効化推奨

  lifecycle {
    prevent_destroy = true  # 誤削除防止を有効化
  }
}
```

---

## まとめ

第2章では以下の内容を学習しました。

- ECRの概要とDocker Hubとの違い
- ECRリポジトリの作成と設定
- ライフサイクルポリシーによる自動削除
- リポジトリポリシーとアクセス制御
- Dockerイメージのプッシュ方法
- for_eachを使った複数リポジトリ管理
- **リソースの削除方法とエラー対処**

次の第3章では、ECS Fargateを使用してコンテナを実行する方法を学習します。
