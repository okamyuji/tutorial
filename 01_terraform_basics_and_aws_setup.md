# 第1章：Terraform基礎とAWS環境準備

## この章で学ぶこと

### Before（開始前）

- Terraformについて知らない
- AWSのリソースを手動で作成している
- Infrastructure as Codeの概念が分からない

### After（完了後）

- Terraformの基本的なワークフローを理解している
- HCL構文でリソースを定義できる
- VPCとサブネットをTerraformで構築できる
- 状態管理の基礎を理解している

**所要時間**: 約2〜3時間  
**概算コスト**: ほぼ無料（VPC、サブネット、IGWは無料）  
**terraform apply実行時間**: 約1〜2分

---

## 1.1 はじめに

### 1.1.1 このチュートリアルで学ぶこと

本チュートリアルでは、Terraformを使ってAWS上にコンテナ基盤を構築する方法を学びます。第1章ではTerraformの基礎とAWS環境の準備を行います。

### 1.1.2 前提条件と必要な環境

以下の環境が必要です。

- AWSアカウント（無料枠で実施可能）
- ローカルPC（Windows/Mac/Linux）
- テキストエディタ（VS Code推奨）
- ターミナル操作の基本知識

### 1.1.3 Infrastructure as Code（IaC）とは

Infrastructure as Codeは、インフラをコードで管理する手法です。手動でAWSコンソールを操作する代わりに、コードでリソースを定義します。これにより、以下のメリットがあります。

- バージョン管理が可能
- 環境の再現性が高い
- レビューとテストができる
- ドキュメントとしても機能する

## 1.2 Terraformの基本概念

### 1.2.1 Terraformとは何か

TerraformはHashiCorp社が開発したオープンソースのIaCツールです。AWS、Azure、GCPなど複数のクラウドプロバイダーに対応しています。

### 1.2.2 宣言的構成管理の考え方

Terraformは宣言的な記述方式を採用しています。「どうやって作るか」ではなく「何を作るか」を記述します。

```hcl
# 宣言的な記述例
resource "aws_s3_bucket" "example" {
  bucket = "my-terraform-bucket"
}
```

この記述により、Terraformが自動的に必要な手順を判断して実行します。

### 1.2.3 Terraformのワークフロー

Terraformの基本的なワークフローは以下の4つです。

1. terraform init：プロバイダープラグインをダウンロード
2. terraform plan：変更内容を事前確認
3. terraform apply：実際にリソースを作成
4. terraform destroy：リソースを削除

## 1.3 HCL（HashiCorp Configuration Language）入門

### 1.3.1 基本構文とブロック構造

HCLはTerraformの設定ファイルを記述する言語です。基本的なブロック構造を見ていきます。

```hcl
# ブロックタイプ "ラベル1" "ラベル2" {
#   引数 = 値
# }

terraform {
  required_version = ">= 1.0"
}
```

### 1.3.2 リソースブロックの書き方

リソースブロックはAWSのリソースを定義します。

```hcl
resource "aws_instance" "web" {
  ami           = "ami-0c55b159cbfafe1f0"
  instance_type = "t2.micro"

  tags = {
    Name = "WebServer"
  }
}
```

### 1.3.3 変数（variable）と出力（output）

変数を使うことで、コードの再利用性が高まります。

```hcl
variable "region" {
  description = "AWSリージョン"
  type        = string
  default     = "ap-northeast-1"
}

output "instance_id" {
  description = "EC2インスタンスのID"
  value       = aws_instance.web.id
}
```

### 1.3.4 データソースの活用

データソースは既存のリソース情報を取得します。

```hcl
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]
  
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-focal-20.04-amd64-server-*"]
  }
}
```

## 1.4 AWS環境のセットアップ

### 1.4.1 AWSアカウントの準備

AWSの公式サイトからアカウントを作成します。クレジットカード情報の登録が必要ですが、無料枠内であれば課金されません。

### 1.4.2 IAMユーザーとアクセスキーの設定

ルートユーザーではなく、IAMユーザーを作成して使用します。

#### ⚠️ セキュリティに関する重要な注意事項

本チュートリアルでは学習目的でIAMユーザーとアクセスキーを使用しますが、本番環境では以下のベストプラクティスに従ってください：

- **推奨**: IAM RoleとOIDC認証を使用（特にCI/CD環境）
- アクセスキーは定期的にローテーション（90日ごと推奨）
- 最小権限の原則に従い、必要な権限のみを付与
- MFA（多要素認証）を有効化
- アクセスキーをコードやGitにコミットしない
- 不要になったアクセスキーは即座に削除

#### IAMユーザーの作成手順

1. AWSコンソールでIAMサービスを開く
2. 「ユーザー」から新規ユーザーを作成
3. 学習用として「AdministratorAccess」ポリシーをアタッチ（本番環境では最小権限を設定）
4. アクセスキーとシークレットアクセスキーを取得
5. **重要**: アクセスキーは安全な場所に保管し、決してGitにコミットしないこと

### 1.4.3 AWS CLIの設定と認証確認

AWS CLIをインストールして認証情報を設定します。

```bash
# AWS CLIのインストール確認
aws --version
# 出力例: aws-cli/2.13.0 Python/3.11.4 Darwin/23.0.0 exe/x86_64

# 認証情報の設定
aws configure
AWS Access Key ID [None]: YOUR_ACCESS_KEY
AWS Secret Access Key [None]: YOUR_SECRET_KEY
Default region name [None]: ap-northeast-1
Default output format [None]: json

# 認証確認
aws sts get-caller-identity
# 出力例:
# {
#     "UserId": "AIDACKCEVSQ6C2EXAMPLE",
#     "Account": "123456789012",
#     "Arn": "arn:aws:iam::123456789012:user/terraform-user"
# }
```

## 1.5 最初のTerraformプロジェクト

### 1.5.1 プロジェクトディレクトリ構成

以下のディレクトリ構成でプロジェクトを作成します。

```shell
terraform-aws-tutorial/
├── main.tf
├── variables.tf
├── outputs.tf
└── terraform.tfvars
```

### 1.5.2 AWSプロバイダーの設定

main.tfファイルにAWSプロバイダーを設定します。

```hcl
terraform {
  required_version = ">= 1.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}
```

variables.tfファイルに変数を定義します。

```hcl
variable "region" {
  description = "AWSリージョン"
  type        = string
  default     = "ap-northeast-1"
}

variable "vpc_cidr" {
  description = "VPCのCIDRブロック"
  type        = string
  default     = "10.0.0.0/16"
}
```

### 1.5.3 VPCリソースの作成（実践）

VPCを作成するコードをmain.tfに追加します。

```hcl
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true
  
  tags = {
    Name = "terraform-tutorial-vpc"
  }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "${var.region}a"
  map_public_ip_on_launch = true
  
  tags = {
    Name = "terraform-tutorial-public-subnet"
  }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  
  tags = {
    Name = "terraform-tutorial-igw"
  }
}
```

outputs.tfファイルに出力を定義します。

```hcl
output "vpc_id" {
  description = "VPCのID"
  value       = aws_vpc.main.id
}

output "subnet_id" {
  description = "サブネットのID"
  value       = aws_subnet.public.id
}
```

実際にリソースを作成します。

```bash
# 初期化
terraform init

# 実行計画の確認
terraform plan

# リソースの作成
terraform apply
```

### 1.5.4 terraform.tfstateと状態管理の基礎

terraform applyを実行すると、terraform.tfstateファイルが作成されます。このファイルには現在のリソース状態が記録されています。

状態ファイルの役割は以下の通りです。

- 実際のインフラとコードの対応関係を管理
- 変更差分の検出に使用
- リソース間の依存関係を追跡

重要なポイントとして、このファイルには機密情報が含まれる可能性があるため、Gitにコミットしないようにします。

## 1.6 ベストプラクティス

### 1.6.1 ファイル命名規則

以下の命名規則を推奨します。

- main.tf：メインのリソース定義
- variables.tf：変数定義
- outputs.tf：出力定義
- terraform.tfvars：変数の値
- versions.tf：Terraformとプロバイダーのバージョン指定

### 1.6.2 .gitignoreの設定

以下の内容で.gitignoreファイルを作成します。

```text
# Terraform関連
.terraform/
*.tfstate
*.tfstate.*
crash.log
override.tf
override.tf.json
*_override.tf
*_override.tf.json

# 機密情報
terraform.tfvars
*.auto.tfvars
```

### 1.6.3 機密情報の取り扱い

機密情報は以下の方法で管理します。

- 環境変数を使用
- AWS Secrets Managerを活用
- terraform.tfvarsをGitignoreに追加
- 変数にsensitive属性を設定

```hcl
variable "db_password" {
  description = "データベースのパスワード"
  type        = string
  sensitive   = true
}
```

これで第1章の内容は完了です。次の章に進む前に、復習問題で理解度を確認しましょう。

---

## 復習問題

問題1：Terraformのワークフローで、変更内容を事前確認するコマンドはどれですか。

A. terraform init
B. terraform plan
C. terraform apply
D. terraform show

問題2：以下のHCLコードで誤っている箇所はどこですか。

```hcl
resource "aws_s3_bucket" "example" {
  bucket = "my-bucket"
  acl    = "private"
  
  tags = {
    Name: "MyBucket"
  }
}
```

A. resource宣言
B. bucket属性
C. tags内の記法
D. 誤りはない

問題3：terraform.tfstateファイルについて正しい説明はどれですか。

A. Gitにコミットすべきファイルである
B. リソースの状態を記録するファイルである
C. プロバイダーの設定ファイルである
D. 手動で編集すべきファイルである

問題4：データソースの役割として正しいものはどれですか。

A. 新しいリソースを作成する
B. 既存のリソース情報を取得する
C. リソースを削除する
D. リソースを更新する

問題5：変数にsensitive属性を設定する主な目的はどれですか。

A. 変数の型を指定するため
B. 機密情報をログに出力しないため
C. 変数のデフォルト値を設定するため
D. 変数の説明を追加するため

---

## 解説と模範解答

問題1：正解はB

terraform planコマンドは、実際にリソースを作成する前に変更内容を確認するために使用します。このコマンドにより、何が作成・変更・削除されるかを事前に把握できます。

問題2：正解はC

tagsブロック内では「=」を使用します。HCLでは「:」ではなく「=」で値を割り当てます。正しくは「Name = "MyBucket"」と記述します。

問題3：正解はB

terraform.tfstateファイルはリソースの現在の状態を記録する重要なファイルです。機密情報が含まれる可能性があるため、Gitにはコミットせず、リモートバックエンドで管理するのが推奨されます。

問題4：正解はB

データソースは既存のリソース情報を参照するために使用します。新しいリソースを作成するのではなく、すでに存在するリソースの情報を取得して、他のリソース定義で利用できます。

問題5：正解はB

sensitive属性を設定すると、terraform planやapplyの出力時に変数の値がマスクされます。これにより、パスワードなどの機密情報がログに平文で表示されることを防ぎます。

---

## 1.7 リソースの削除

### 1.7.1 terraform destroyによるリソース削除

Terraformで作成したリソースを削除するには、`terraform destroy`コマンドを使用します。このコマンドは、terraform.tfstateファイルに記録されているすべてのリソースを削除します。

```bash
# 削除されるリソースの確認
terraform plan -destroy

# リソースの削除実行
terraform destroy

# 確認プロンプトが表示されます
# Do you really want to destroy all resources?
# Terraform will destroy all your managed infrastructure, as shown above.
# There is no undo. Only 'yes' will be accepted to confirm.
# 
# Enter a value: yes
```

### 1.7.2 削除の確認

リソースが正常に削除されたことを確認します。

```bash
# AWSコンソールでVPCが削除されていることを確認
aws ec2 describe-vpcs --filters "Name=tag:Name,Values=terraform-tutorial-vpc"

# 出力が空であれば削除成功
# {
#     "Vpcs": []
# }
```

### 1.7.3 削除時の注意事項

#### 依存関係による削除エラー

リソース間に依存関係がある場合、削除順序が重要です。Terraformは自動的に依存関係を解決しますが、以下のような場合にエラーが発生することがあります。

- サブネット内にEC2インスタンスが存在する
- VPCにアタッチされたリソースが残っている
- セキュリティグループが使用中

エラーが発生した場合の対処法：

```bash
# エラーメッセージを確認
terraform destroy

# 特定のリソースのみを削除
terraform destroy -target=aws_instance.example

# すべての依存リソースを削除してから再実行
terraform destroy
```

#### 削除保護されたリソース

本番環境では、重要なリソースに削除保護を設定することができます。

```hcl
resource "aws_vpc" "main" {
  cidr_block = var.vpc_cidr
  
  lifecycle {
    prevent_destroy = true  # 削除保護
  }
  
  tags = {
    Name = "production-vpc"
  }
}
```

削除保護が設定されている場合、`terraform destroy`は失敗します。削除するには、まず`prevent_destroy = false`に変更してから実行します。

### 1.7.4 部分的な削除

特定のリソースのみを削除したい場合は、以下の方法があります。

#### 方法1：terraform destroyでターゲット指定

```bash
# 特定のリソースのみ削除
terraform destroy -target=aws_internet_gateway.main

# 複数のリソースを指定
terraform destroy -target=aws_subnet.public -target=aws_internet_gateway.main
```

#### 方法2：コードから削除してapply

```bash
# 1. main.tfから削除したいリソースのブロックを削除
# 2. terraform planで確認
terraform plan

# 3. 変更を適用
terraform apply
```

### 1.7.5 状態ファイルのクリーンアップ

すべてのリソースを削除した後、以下のファイルをクリーンアップします。

```bash
# Terraformの状態ファイルとディレクトリを削除
rm -rf .terraform/
rm -f terraform.tfstate
rm -f terraform.tfstate.backup
rm -f .terraform.lock.hcl
```

⚠️ **注意**: 状態ファイルを削除すると、Terraformはリソースを管理できなくなります。リソースを削除してから状態ファイルを削除してください。

### 1.7.6 コスト管理のベストプラクティス

学習環境では、使用しないリソースは必ず削除してコストを抑えましょう。

```bash
# 毎日の作業終了時にリソースを削除
terraform destroy

# 翌日、必要に応じて再作成
terraform apply
```

VPC、サブネット、インターネットゲートウェイは無料ですが、今後の章で作成するEC2、ECS、EKSなどのリソースは課金対象となるため、使用後は必ず削除してください。

---

## まとめ

第1章では以下の内容を学習しました。

- Terraformの基本概念とワークフロー
- HCL構文の基礎
- AWS環境のセットアップ
- VPCとサブネットの作成
- 状態管理の基礎
- **リソースの削除方法**

次の第2章では、ECRを使用したコンテナレジストリの構築を学習します。
