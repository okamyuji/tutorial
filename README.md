# Terraform AWS コンテナ基盤構築チュートリアル

このリポジトリには、TerraformでAWS上にコンテナ基盤を構築するための包括的なチュートリアルが含まれています。

## 📚 チュートリアル構成

### [第1章：Terraform基礎とAWS環境準備](./01_terraform_basics_and_aws_setup.md)

- Terraformの基本概念とワークフロー
- HCL構文の基礎
- VPCとサブネットの作成
- **実装コード**: `chapter01/`

### [第2章：ECRでコンテナレジストリを構築](./02_building_container_registry_with_ecr.md)

- ECRリポジトリの作成
- ライフサイクルポリシーの設定
- イメージスキャンとセキュリティ
- **実装コード**: `chapter02/`

### [第3章：ECS Fargateでコンテナを動かす](./03_running_containers_with_ecs_fargate.md)

- VPCとネットワーク基盤の構築
- ECSクラスターとタスク定義
- ALBとの連携
- **実装コード**: `chapter03/`

### [第4章：EKSでKubernetesクラスターを構築](./04_building_kubernetes_cluster_with_eks.md)

- EKSクラスターの作成
- マネージドノードグループの設定
- kubectlでの操作
- **実装コード**: `chapter04/`

### [第5章：本番運用を見据えた設計パターン](./05_production_ready_design_patterns.md)

- Terraformのモジュール化
- リモートバックエンドの設定
- CI/CDパイプライン
- **実装コード**: `chapter05/`

## 🔒 セキュリティスキャン（Checkov）

### セットアップ

```bash
mise install                              # Python 3.11をインストール
mise exec -- pip install checkov          # Checkovをインストール
```

### スキャン実行

```bash
# 全章スキャン
mise run checkov

# 個別スキャン
mise run checkov-chapter01
mise run checkov-chapter02
```

### 実装済みセキュリティ対策

| 対策 | 第1章 | 第2章 | 第3章 |
|------|-------|-------|-------|
| VPCフローログ（KMS暗号化） | ✅ | - | - |
| CloudWatch Logs暗号化 | ✅ | - | - |
| ECRリポジトリ暗号化 | - | ✅ | - |
| KMSキーローテーション | ✅ | ✅ | - |
| IAM最小権限設定 | ✅ | - | ✅ |
| デフォルトSG制限 | ✅ | - | - |

**スキャン結果**: 第1章 16/16合格、第2章 7/7合格

## 🚀 実装コードの検証結果

すべての章のTerraformコードは以下の検証をパスしています：

### ✅ 第1章（VPC基礎）

```bash
cd chapter01
terraform init    # ✅ 成功
terraform validate # ✅ 成功
terraform plan    # ✅ 3リソース作成予定
```

### ✅ 第2章（ECR）

```bash
cd chapter02
terraform init    # ✅ 成功
terraform validate # ✅ 成功
terraform plan    # ✅ 2リソース作成予定
```

### ✅ 第3章（ECS Fargate）

```bash
cd chapter03
terraform init    # ✅ 成功
terraform validate # ✅ 成功
terraform plan    # ✅ 複数リソース作成予定
```

**含まれるリソース**: VPC、サブネット、NAT Gateway、ALB、ECSクラスター、タスク定義、サービス

### ✅ 第4章（EKS）

```bash
cd chapter04
terraform init    # ✅ 成功
terraform validate # ✅ 成功
terraform plan    # ✅ 複数リソース作成予定
```

**含まれるリソース**: VPC、サブネット、EKSクラスター、マネージドノードグループ

### ✅ 第5章（モジュール化）

```bash
cd chapter05/environments/development
terraform init    # ✅ 成功（モジュール読み込み）
terraform validate # ✅ 成功
terraform plan    # ✅ 6リソース作成予定
```

**特徴**: 再利用可能なVPCモジュール、環境分離

## 📁 ディレクトリ構造

```shell
terraform-aws-tutorial/
├── README.md                           # このファイル
├── 00_introduction.md                  # イントロダクション
├── 01_terraform_basics_and_aws_setup.md
├── 02_building_container_registry_with_ecr.md
├── 03_running_containers_with_ecs_fargate.md
├── 04_building_kubernetes_cluster_with_eks.md
├── 05_production_ready_design_patterns.md
│
├── chapter01/                          # 第1章実装コード
│   ├── main.tf
│   ├── variables.tf
│   └── outputs.tf
│
├── chapter02/                          # 第2章実装コード
│   ├── main.tf
│   ├── variables.tf
│   └── outputs.tf
│
├── chapter03/                          # 第3章実装コード
│   ├── main.tf
│   ├── variables.tf
│   └── outputs.tf
│
├── chapter04/                          # 第4章実装コード
│   ├── main.tf
│   ├── variables.tf
│   └── outputs.tf
│
└── chapter05/                          # 第5章実装コード
    ├── modules/
    │   └── vpc/
    │       ├── main.tf
    │       ├── variables.tf
    │       └── outputs.tf
    └── environments/
        └── development/
            ├── main.tf
            ├── variables.tf
            └── outputs.tf
```

## 🛠️ 使い方

### 前提条件

1. **Terraform**: バージョン 1.0以上

   ```bash
   terraform --version
   ```

2. **AWS CLI**: 設定済み

   ```bash
   aws configure
   aws sts get-caller-identity
   ```

3. **必要な権限**: EC2、VPC、ECS、EKS、ECR、IAMの作成権限

### 各章の実行手順

```bash
# 第1章の例
cd chapter01

# 初期化
terraform init

# 実行計画の確認
terraform plan

# リソースの作成（実際にAWSリソースが作成されます）
terraform apply

# リソースの削除
terraform destroy
```

## ⚠️ 重要な注意事項

### コストについて

各章で作成されるリソースには以下のコストが発生します：

- **第1章**: ほぼ無料（VPC、サブネット、IGWは無料）
- **第2章**: 約$0.01〜0.05/日（ECRストレージ）
- **第3章**: 約$3〜5/日（NAT Gateway、ALB、Fargate）
- **第4章**: 約$6〜7/日（EKSクラスター、ノード、NAT Gateway）
- **第5章**: 約$0.01/日（VPCのみ）

**💡 コスト削減のヒント**:

- 学習後は必ず`terraform destroy`でリソースを削除
- NAT Gatewayは高コスト（$0.045/時間）なので優先的に削除
- 開発環境ではSpotインスタンスやFargate Spotを活用

### セキュリティについて

- チュートリアルのコードは学習目的です
- 本番環境では以下を実施してください：
    - セキュリティグループの制限強化
    - IAMロールの最小権限設定
    - Secrets Managerの使用
    - プライベートサブネットの活用
    - VPCエンドポイントの設定

## 🔧 トラブルシューティング

### よくあるエラー

#### 1. 認証エラー

```text
Error: error configuring Terraform AWS Provider: no valid credential sources
```

**解決方法**: `aws configure`を実行してAWS認証情報を設定

#### 2. リージョンの利用可能ゾーン不足

```text
Error: insufficient availability zones
```

**解決方法**: `variables.tf`でリージョンを変更

#### 3. リソース削除エラー

```text
Error: DependencyViolation
```

**解決方法**: 各章の「リソースの削除」セクションを参照

## 📖 学習の進め方

1. **第1章から順番に進める**: 各章は前章の知識を前提としています
2. **実際にコードを実行**: `terraform plan`で確認後、`terraform apply`を実行
3. **コストを意識**: 高コストリソース（NAT Gateway、EKS）は学習後すぐに削除
4. **復習問題を解く**: 各章末の復習問題で理解度を確認
5. **削除手順を確認**: 各章の「リソースの削除」セクションを必ず読む

## 🎯 次のステップ

チュートリアル完了後は以下に挑戦してください：

1. **実践プロジェクト**: 実際のアプリケーションをデプロイ
2. **CI/CD構築**: GitHub Actionsでパイプライン構築
3. **マルチリージョン**: 複数リージョンへの展開
4. **認定資格**: AWS/HashiCorp認定資格の取得

## 📝 ライセンス

このチュートリアルは教育目的で提供されています。

## 🤝 貢献

フィードバックや改善提案は大歓迎です！

---

**最終検証日**: 2026-01-17  
**Terraformバージョン**: 1.0+  
**AWS Providerバージョン**: 5.100.0  
**検証ステータス**: ✅ 全章検証済み
