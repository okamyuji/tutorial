# 第4章：EKSでKubernetesクラスターを構築する

## この章で学ぶこと

### Before（開始前）

- Kubernetesの基本概念が分からない
- EKSとECSの違いが分からない
- クラスター構築の手順が分からない

### After（完了後）

- EKSクラスターを構築できる
- マネージドノードグループを作成できる
- kubectlでクラスターを操作できる
- EKSアドオンを管理できる

**所要時間**: 約3〜4時間  
**概算コスト**: 約$3〜5/日（内訳: EKSクラスター $2.4/日、ノード（t3.medium×2）約$1〜3/日）  
**terraform apply実行時間**: 約10〜15分（クラスター作成に時間がかかります）

**⚠️ 重要な注意事項**  

- EKSクラスターは作成に10〜15分かかります。気長に待ちましょう
- EKSクラスターは時間単位で課金されるため、実習後は必ず削除してください
- Kubernetesを使用する予定がない場合は、この章をスキップしてECSを使用することを推奨します

---

## 4.1 EKSの概要

### 4.1.1 Kubernetesの基礎概念

Kubernetesは、コンテナ化されたアプリケーションのデプロイ、スケーリング、管理を自動化するオープンソースのコンテナオーケストレーションプラットフォームです。

Kubernetesの主要な概念を理解しましょう。

- クラスター：Kubernetesを実行する環境全体
- ノード：コンテナを実行する物理マシンまたは仮想マシン
- ポッド：1つ以上のコンテナをグループ化した最小デプロイ単位
- サービス：ポッドへのネットワークアクセスを提供
- デプロイメント：ポッドのレプリカを管理
- 名前空間：リソースを論理的に分離

### 4.1.2 EKSとセルフマネージドK8sの違い

Amazon Elastic Kubernetes Service（EKS）は、AWSが提供するマネージド型のKubernetesサービスです。

セルフマネージドKubernetesでは、コントロールプレーンの構築、アップグレード、パッチ適用、高可用性の確保などを全て自分で行う必要があります。これには専門知識と運用コストがかかります。

EKSを使用すると、コントロールプレーンはAWSが管理します。セキュリティパッチの適用、バックアップ、高可用性の確保が自動化されます。ユーザーはワーカーノードとアプリケーションの管理に集中できます。

### 4.1.3 ECSとEKSの使い分け

ECSとEKSのどちらを選択すべきかは、要件によって異なります。

ECSは、シンプルなコンテナアプリケーションに適しています。AWSネイティブのサービスで、学習コストが低く、素早く始められます。Kubernetesの知識は不要です。

EKSは、複雑なマイクロサービスアーキテクチャや、マルチクラウド戦略を持つ組織に適しています。Kubernetesの標準的な機能が使え、他のクラウドへの移行も容易です。ただし、Kubernetesの知識が必要になります。

## 4.2 EKS構築の前提条件

### 4.2.1 kubectlのインストールと設定

kubectlは、Kubernetesクラスターを操作するためのコマンドラインツールです。

#### バージョン互換性について

kubectlのバージョンは、Kubernetesクラスターのバージョンと
±1マイナーバージョン以内である必要があります。
例えば、Kubernetes 1.28のクラスターには、kubectl 1.27、1.28、1.29が
使用できます。

LinuxまたはmacOSでのインストール方法は以下の通りです。

```bash
# バージョンを確認してダウンロード
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"

# 実行権限を付与
chmod +x kubectl

# パスの通った場所に移動
sudo mv kubectl /usr/local/bin/

# インストール確認
kubectl version --client
```

Windowsの場合は、公式ドキュメントを参照してインストールします。

### 4.2.2 必要なIAMポリシーの理解

EKSクラスターを作成するには、適切なIAM権限が必要です。

最小限必要な権限は以下の通りです。

- EKSクラスターの作成と管理
- EC2リソースの作成と管理
- IAMロールとポリシーの作成
- VPCとネットワークリソースの管理

本番環境では、最小権限の原則に従って必要な権限のみを付与します。

### 4.2.3 eksctlとTerraformの比較

eksctlは、EKSクラスターを簡単に作成できるコマンドラインツールです。

eksctlは素早くクラスターを作成できますが、インフラの状態管理やバージョン管理が難しくなります。一方、Terraformは宣言的な記述でインフラ全体を管理でき、Git管理やコードレビューが可能です。

本チュートリアルでは、再現性と保守性を重視してTerraformを使用します。

## 4.3 EKSクラスターの作成

### 4.3.1 クラスターIAMロールの作成

EKSクラスターが他のAWSサービスを呼び出すためのIAMロールを作成します。

```hcl
resource "aws_iam_role" "eks_cluster" {
  name = "eks-cluster-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "eks.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "eks_cluster_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
  role       = aws_iam_role.eks_cluster.name
}

resource "aws_iam_role_policy_attachment" "eks_vpc_resource_controller" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSVPCResourceController"
  role       = aws_iam_role.eks_cluster.name
}
```

### 4.3.2 クラスターリソースの定義

EKSクラスターを作成します。

```hcl
resource "aws_eks_cluster" "main" {
  name     = "my-eks-cluster"
  role_arn = aws_iam_role.eks_cluster.arn
  version  = "1.28"

  vpc_config {
    subnet_ids              = concat(aws_subnet.public[*].id, aws_subnet.private[*].id)
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = ["0.0.0.0/0"]
  }

  enabled_cluster_log_types = [
    "api", "audit", "authenticator",
    "controllerManager", "scheduler"
  ]

  depends_on = [
    aws_iam_role_policy_attachment.eks_cluster_policy,
    aws_iam_role_policy_attachment.eks_vpc_resource_controller
  ]

  tags = {
    Name = "my-eks-cluster"
  }
}
```

### 4.3.3 クラスターセキュリティグループ

EKSクラスターは自動的にセキュリティグループを作成しますが、追加のルールが必要な場合は手動で設定できます。

```hcl
resource "aws_security_group_rule" "cluster_ingress_workstation_https" {
  description       = "Allow workstation to communicate with the cluster API Server"
  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}
```

### 4.3.4 Kubernetes APIエンドポイント設定

APIエンドポイントのアクセス設定を制御できます。

プライベートアクセスを有効にすると、VPC内からクラスターにアクセスできます。パブリックアクセスを有効にすると、インターネットからアクセスできます。セキュリティを重視する場合は、パブリックアクセスを無効にするか、アクセス元のCIDRを制限します。

```hcl
vpc_config {
  subnet_ids              = concat(aws_subnet.public[*].id, aws_subnet.private[*].id)
  endpoint_private_access = true
  endpoint_public_access  = true
  public_access_cidrs     = ["203.0.113.0/24"]
}
```

## 4.4 ノードグループの構築

### 4.4.1 マネージドノードグループとは

マネージドノードグループは、EKSがワーカーノードのライフサイクルを自動的に管理する機能です。

ノードのプロビジョニング、更新、スケーリングがAWSによって自動化されます。セルフマネージドノードグループと比較して、運用負荷が大幅に削減されます。

### 4.4.2 ノードIAMロールの作成

ワーカーノードが使用するIAMロールを作成します。

```hcl
resource "aws_iam_role" "eks_node_group" {
  name = "eks-node-group-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "eks_worker_node_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
  role       = aws_iam_role.eks_node_group.name
}

resource "aws_iam_role_policy_attachment" "eks_cni_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
  role       = aws_iam_role.eks_node_group.name
}

resource "aws_iam_role_policy_attachment" "eks_container_registry_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
  role       = aws_iam_role.eks_node_group.name
}
```

### 4.4.3 ノードグループリソースの定義

マネージドノードグループを作成します。

```hcl
resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "my-node-group"
  node_role_arn   = aws_iam_role.eks_node_group.arn
  subnet_ids      = aws_subnet.private[*].id

  instance_types = ["t3.medium"]
  capacity_type  = "ON_DEMAND"

  scaling_config {
    desired_size = 2
    max_size     = 4
    min_size     = 1
  }

  update_config {
    max_unavailable = 1
  }

  depends_on = [
    aws_iam_role_policy_attachment.eks_worker_node_policy,
    aws_iam_role_policy_attachment.eks_cni_policy,
    aws_iam_role_policy_attachment.eks_container_registry_policy
  ]

  tags = {
    Name = "my-node-group"
  }
}
```

### 4.4.4 スケーリング設定

ノードグループのスケーリング設定を調整できます。

```hcl
scaling_config {
  desired_size = 2
  max_size     = 10
  min_size     = 1
}
```

desired_sizeは通常時に維持するノード数です。min_sizeは最小ノード数、max_sizeは最大ノード数を指定します。

Cluster Autoscalerを使用すると、ポッドの要求に応じて自動的にノード数を調整できます。

## 4.5 kubeconfigの設定

### 4.5.1 aws eks update-kubeconfigの実行

クラスターが作成されたら、kubeconfigを設定してクラスターにアクセスできるようにします。

```bash
aws eks update-kubeconfig --region ap-northeast-1 --name my-eks-cluster
```

このコマンドにより、~/.kube/configファイルが更新され、kubectlでクラスターを操作できるようになります。

### 4.5.2 クラスターへの接続確認

クラスターに接続できることを確認します。

```bash
# クラスター情報の確認
kubectl cluster-info

# ノードの確認
kubectl get nodes

# システムポッドの確認
kubectl get pods -n kube-system
```

### 4.5.3 local-execプロビジョナーの活用

Terraformでkubeconfigの設定を自動化できます。

```hcl
resource "null_resource" "kubeconfig" {
  provisioner "local-exec" {
    command = "aws eks update-kubeconfig --region ${var.region} --name ${aws_eks_cluster.main.name}"
  }

  depends_on = [aws_eks_cluster.main]
}
```

ただし、local-execプロビジョナーは実行環境に依存するため、チーム開発では注意が必要です。

## 4.6 EKSアドオン

### 4.6.1 CoreDNS、kube-proxy、VPC CNI

EKSクラスターには、デフォルトで以下のアドオンがインストールされます。

- CoreDNS：クラスター内のDNSサービスを提供
- kube-proxy：サービスのネットワークルールを管理
- VPC CNI：ポッドにVPCのIPアドレスを割り当て

これらのアドオンは、Kubernetesの基本機能を提供するために必要です。

### 4.6.2 アドオンのTerraform管理

アドオンをTerraformで明示的に管理できます。

```hcl
resource "aws_eks_addon" "coredns" {
  cluster_name = aws_eks_cluster.main.name
  addon_name   = "coredns"
  addon_version = "v1.10.1-eksbuild.2"

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  depends_on = [aws_eks_node_group.main]
}

resource "aws_eks_addon" "kube_proxy" {
  cluster_name  = aws_eks_cluster.main.name
  addon_name    = "kube-proxy"
  addon_version = "v1.28.1-eksbuild.1"

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
}

resource "aws_eks_addon" "vpc_cni" {
  cluster_name  = aws_eks_cluster.main.name
  addon_name    = "vpc-cni"
  addon_version = "v1.14.1-eksbuild.1"

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
}
```

### 4.6.3 バージョン管理の考え方

アドオンのバージョンは、Kubernetesのバージョンと互換性がある必要があります。

アドオンのバージョンを確認するには、以下のコマンドを使用します。

```bash
aws eks describe-addon-versions --addon-name vpc-cni --kubernetes-version 1.28

# 出力例（抜粋）:
# {
#     "addons": [
#         {
#             "addonName": "vpc-cni",
#             "addonVersions": [
#                 {
#                     "addonVersion": "v1.14.1-eksbuild.1",
#                     "compatibilities": [
#                         {
#                             "clusterVersion": "1.28",
#                             "defaultVersion": true
#                         }
#                     ]
#                 }
#             ]
#         }
#     ]
# }
```

アップグレード時は、まずテスト環境で検証してから本番環境に適用します。

## 4.7 Fargate Profileの設定（オプション）

### 4.7.1 Fargate Profileとは

Fargate Profileを使用すると、特定の名前空間やラベルを持つポッドをFargateで実行できます。

Fargateでポッドを実行する場合、ワーカーノードの管理が不要になります。小規模なワークロードや、バースト的なワークロードに適しています。

### 4.7.2 名前空間セレクターの設定

Fargate Profileを作成するには、まずFargate用のIAMロールが必要です。

```hcl
resource "aws_iam_role" "eks_fargate_profile" {
  name = "eks-fargate-profile-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "eks-fargate-pods.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "eks_fargate_pod_execution_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSFargatePodExecutionRolePolicy"
  role       = aws_iam_role.eks_fargate_profile.name
}

resource "aws_eks_fargate_profile" "main" {
  cluster_name           = aws_eks_cluster.main.name
  fargate_profile_name   = "my-fargate-profile"
  pod_execution_role_arn = aws_iam_role.eks_fargate_profile.arn
  subnet_ids             = aws_subnet.private[*].id

  selector {
    namespace = "fargate"
  }

  selector {
    namespace = "default"
    labels = {
      workload-type = "fargate"
    }
  }
}
```

### 4.7.3 Fargateでのポッド実行

Fargate Profileで指定した名前空間にポッドをデプロイすると、自動的にFargateで実行されます。

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: my-app
  namespace: fargate
spec:
  containers:
  - name: app
    image: nginx:latest
    ports:
    - containerPort: 80
```

このマニフェストをapplyすると、ポッドはFargateで起動します。

これで第4章の内容は完了です。次の章に進む前に、復習問題で理解度を確認しましょう。

---

## 復習問題

問題1：EKSとセルフマネージドKubernetesの主な違いはどれですか。

A. EKSはコンテナを実行できない
B. EKSはコントロールプレーンをAWSが管理する
C. EKSはKubernetesと互換性がない
D. EKSはワーカーノードを自動で管理する

問題2：マネージドノードグループに必要なIAMポリシーとして適切でないものはどれですか。

A. AmazonEKSWorkerNodePolicy
B. AmazonEKS_CNI_Policy
C. AmazonEC2ContainerRegistryReadOnly
D. AmazonS3FullAccess

問題3：kubeconfigを設定するためのAWS CLIコマンドはどれですか。

A. aws eks get-config
B. aws eks update-kubeconfig
C. aws eks configure
D. aws eks setup-kubeconfig

問題4：EKSクラスターのデフォルトアドオンでないものはどれですか。

A. CoreDNS
B. kube-proxy
C. VPC CNI
D. Cluster Autoscaler

問題5：Fargate Profileで指定できるセレクターの条件として正しいものはどれですか。

A. IPアドレス
B. ノード名
C. 名前空間とラベル
D. ポッド名

問題6：EKSクラスターのAPIエンドポイントで、VPC内からのみアクセスを許可する設定はどれですか。

A. endpoint_private_access = true, endpoint_public_access = true
B. endpoint_private_access = true, endpoint_public_access = false
C. endpoint_private_access = false, endpoint_public_access = true
D. endpoint_private_access = false, endpoint_public_access = false

---

## 解説と模範解答

問題1：正解はB

EKSは、Kubernetesのコントロールプレーン（マスターノード）をAWSが管理します。これにより、アップグレード、パッチ適用、高可用性の確保などの運用作業が自動化されます。ユーザーはワーカーノードとアプリケーションの管理に集中できます。

問題2：正解はD

マネージドノードグループに必要な標準的なポリシーは、AmazonEKSWorkerNodePolicy、AmazonEKS_CNI_Policy、AmazonEC2ContainerRegistryReadOnlyの3つです。AmazonS3FullAccessは標準では不要で、アプリケーションの要件に応じて追加します。

問題3：正解はB

aws eks update-kubeconfigコマンドを使用して、EKSクラスターの認証情報をkubeconfigファイルに追加します。これにより、kubectlでクラスターを操作できるようになります。

問題4：正解はD

CoreDNS、kube-proxy、VPC CNIはEKSクラスターのデフォルトアドオンです。Cluster Autoscalerは別途インストールが必要なオプションのコンポーネントで、ノードの自動スケーリングを提供します。

問題5：正解はC

Fargate Profileのセレクターでは、名前空間とラベルを指定できます。指定した条件に一致するポッドが自動的にFargateで実行されます。これにより、特定のワークロードをサーバーレスで実行できます。

問題6：正解はB

endpoint_private_accessをtrueに、endpoint_public_accessをfalseに設定すると、クラスターのAPIエンドポイントはVPC内からのみアクセス可能になります。この設定はセキュリティを重視する環境で推奨されます。

---

## 4.8 リソースの削除

### 4.8.1 削除前の準備と注意事項

EKSクラスターの削除は、他のAWSリソースと比較して複雑です。以下の点に注意が必要です。

**削除時の重要な注意点**：

1. Kubernetesリソース（Service、Ingress、PVCなど）が作成したAWSリソースは、Terraformで管理されていない
2. LoadBalancerタイプのServiceが作成したELBは手動削除が必要
3. PersistentVolumeClaimが作成したEBSボリュームも手動削除が必要
4. ノードグループの削除には5〜10分かかる場合がある
5. クラスター削除には5〜10分かかる場合がある

**削除順序**：

1. Kubernetesリソース（kubectl delete）
2. Fargate Profile（使用している場合）
3. マネージドノードグループ
4. EKSアドオン
5. EKSクラスター
6. VPCとネットワークリソース

### 4.8.2 Kubernetesリソースの削除

まず、kubectl経由で作成したKubernetesリソースを削除します。

```bash
# 現在のコンテキスト確認
kubectl config current-context

# すべての名前空間のリソース確認
kubectl get all --all-namespaces

# LoadBalancerタイプのServiceを確認（重要）
kubectl get svc --all-namespaces -o wide | grep LoadBalancer

# LoadBalancerタイプのServiceを削除
kubectl delete svc <service-name> -n <namespace>

# デプロイメントとポッドを削除
kubectl delete deployment --all --all-namespaces
kubectl delete pod --all --all-namespaces

# PersistentVolumeClaimを削除（EBSボリュームが作成されている場合）
kubectl get pvc --all-namespaces
kubectl delete pvc --all --all-namespaces

# カスタムリソースを削除
kubectl delete ingress --all --all-namespaces
```

⚠️ **重要**：LoadBalancerタイプのServiceやIngressが残っていると、ELBやNLBがVPCに残り、VPC削除時にエラーが発生します。

### 4.8.3 terraform destroyの実行

Kubernetesリソースを削除した後、Terraformでインフラを削除します。

```bash
# 削除されるリソースの確認
terraform plan -destroy

# リソースの削除実行
terraform destroy

# 確認プロンプトで "yes" を入力
```

**実行時間の目安**：

- ノードグループの削除：約5〜10分
- クラスターの削除：約5〜10分
- VPCとネットワークリソース：約2〜3分
- **合計：約15〜25分**

### 4.8.4 段階的な削除手順（推奨）

エラーを避けるため、以下の順序で段階的に削除することを推奨します。

```bash
# ステップ1：Kubernetesリソースの削除
kubectl delete all --all --all-namespaces
kubectl delete pvc --all --all-namespaces
kubectl delete ingress --all --all-namespaces
# 待機：約1〜2分

# ステップ2：Fargate Profileの削除（使用している場合）
terraform destroy -target=aws_eks_fargate_profile.main
# 待機：約2〜3分

# ステップ3：マネージドノードグループの削除
terraform destroy -target=aws_eks_node_group.main
# 待機：約5〜10分（最も時間がかかる）

# ステップ4：EKSアドオンの削除
terraform destroy -target=aws_eks_addon.coredns
terraform destroy -target=aws_eks_addon.kube_proxy
terraform destroy -target=aws_eks_addon.vpc_cni
# 待機：約1〜2分

# ステップ5：EKSクラスターの削除
terraform destroy -target=aws_eks_cluster.main
# 待機：約5〜10分

# ステップ6：残りのリソースを一括削除
terraform destroy
```

### 4.8.5 削除時のよくあるエラーと対処法

#### エラー1：ResourceInUseException（クラスター削除時）

```text
Error: error deleting EKS Cluster: 
ResourceInUseException: Cluster has nodegroups attached
```

**原因**：ノードグループがまだクラスターにアタッチされている

**対処法**：

```bash
# ノードグループを先に削除
terraform destroy -target=aws_eks_node_group.main

# 削除完了を待ってからクラスターを削除
terraform destroy -target=aws_eks_cluster.main
```

#### エラー2：DependencyViolation（VPC削除時）

```text
Error: error deleting VPC: DependencyViolation: 
The vpc 'vpc-xxxxx' has dependencies and cannot be deleted.
```

**原因**：Kubernetesが作成したELBやENIが残っている

**対処法**：

```bash
# ELBの確認と削除
aws elbv2 describe-load-balancers \
  --query "LoadBalancers[?VpcId=='vpc-xxxxx']" \
  --region ap-northeast-1

aws elbv2 delete-load-balancer \
  --load-balancer-arn <elb-arn> \
  --region ap-northeast-1

# ENIの確認と削除
aws ec2 describe-network-interfaces \
  --filters "Name=vpc-id,Values=vpc-xxxxx" \
  --region ap-northeast-1

# ENIを削除（数分待つと自動削除される場合もある）
aws ec2 delete-network-interface \
  --network-interface-id eni-xxxxx \
  --region ap-northeast-1

# 再度terraform destroyを実行
terraform destroy
```

#### エラー3：クラスター削除がタイムアウト

```text
Error: error waiting for EKS Cluster deletion: timeout while waiting for state to become 'DELETED'
```

**原因**：クラスターの削除に予想以上に時間がかかっている

**対処法**：

```bash
# AWSコンソールまたはCLIでクラスターの状態を確認
aws eks describe-cluster \
  --name my-eks-cluster \
  --region ap-northeast-1

# 状態が "DELETING" の場合は待機
# 状態が "ACTIVE" の場合は、手動で削除を試みる
aws eks delete-cluster \
  --name my-eks-cluster \
  --region ap-northeast-1

# Terraformの状態をリフレッシュ
terraform refresh

# 再度destroyを実行
terraform destroy
```

#### エラー4：EBSボリュームが残っている

```text
Error: error deleting VPC: DependencyViolation: 
The vpc has dependencies and cannot be deleted (EBS volumes attached)
```

**原因**：PersistentVolumeClaimが作成したEBSボリュームが残っている

**対処法**：

```bash
# EBSボリュームの確認
aws ec2 describe-volumes \
  --filters "Name=tag:kubernetes.io/cluster/my-eks-cluster,Values=owned" \
  --region ap-northeast-1

# EBSボリュームを削除
aws ec2 delete-volume \
  --volume-id vol-xxxxx \
  --region ap-northeast-1

# 再度terraform destroyを実行
terraform destroy
```

### 4.8.6 完全削除のための確認スクリプト

以下のスクリプトで、EKS関連のリソースが完全に削除されたか確認できます。

```bash
#!/bin/bash
CLUSTER_NAME="my-eks-cluster"
REGION="ap-northeast-1"

echo "=== EKSクラスター確認 ==="
aws eks describe-cluster --name $CLUSTER_NAME --region $REGION 2>&1 | grep -q "ResourceNotFoundException" && echo "✓ クラスター削除済み" || echo "✗ クラスターが残っています"

echo "=== ノードグループ確認 ==="
aws eks list-nodegroups --cluster-name $CLUSTER_NAME --region $REGION 2>&1 | grep -q "ResourceNotFoundException" && echo "✓ ノードグループ削除済み" || echo "✗ ノードグループが残っています"

echo "=== ELB確認 ==="
ELB_COUNT=$(aws elbv2 describe-load-balancers --region $REGION --query "LoadBalancers[?contains(LoadBalancerName, '$CLUSTER_NAME')] | length(@)" --output text)
[ "$ELB_COUNT" = "0" ] && echo "✓ ELB削除済み" || echo "✗ ELBが $ELB_COUNT 個残っています"

echo "=== EBSボリューム確認 ==="
EBS_COUNT=$(aws ec2 describe-volumes --filters "Name=tag:kubernetes.io/cluster/$CLUSTER_NAME,Values=owned" --region $REGION --query "Volumes | length(@)" --output text)
[ "$EBS_COUNT" = "0" ] && echo "✓ EBSボリューム削除済み" || echo "✗ EBSボリュームが $EBS_COUNT 個残っています"

echo "=== セキュリティグループ確認 ==="
SG_COUNT=$(aws ec2 describe-security-groups --filters "Name=tag:kubernetes.io/cluster/$CLUSTER_NAME,Values=owned" --region $REGION --query "SecurityGroups | length(@)" --output text)
[ "$SG_COUNT" = "0" ] && echo "✓ セキュリティグループ削除済み" || echo "✗ セキュリティグループが $SG_COUNT 個残っています"

echo "=== 完了 ==="
```

### 4.8.7 状態ファイルのクリーンアップ

すべてのリソースを削除した後、状態ファイルをクリーンアップします。

```bash
# Terraformの状態ファイルとディレクトリを削除
rm -rf .terraform/
rm -f terraform.tfstate
rm -f terraform.tfstate.backup
rm -f .terraform.lock.hcl

# kubeconfigからクラスター情報を削除
kubectl config delete-context <context-name>
kubectl config delete-cluster <cluster-name>
kubectl config unset users.<user-name>
```

### 4.8.8 コスト削減のベストプラクティス

**日次コスト（概算）**：

- EKSクラスター：$2.40/日（$0.10/時間 × 24時間）
- マネージドノードグループ（t3.medium × 2）：約$1.4〜2.8/日
- NAT Gateway（2つ）：約$2.16/日
- **合計：約$5.96〜7.36/日**

**月次コスト（概算）**：約$180〜220/月

**コスト削減のヒント**：

1. **学習環境では毎日削除**

```bash
# 作業終了時
terraform destroy

# 翌日、必要に応じて再作成
terraform apply
```

1. **ノードグループをSpotインスタンスに**

```hcl
resource "aws_eks_node_group" "main" {
  # ...
  capacity_type = "SPOT"  # ON_DEMANDから変更（約70%コスト削減）
  
  instance_types = ["t3.medium", "t3a.medium", "t2.medium"]  # 複数指定で可用性向上
}
```

1. **開発環境ではノード数を最小化**

```hcl
scaling_config {
  desired_size = 1  # 2から1に変更
  max_size     = 2  # 4から2に変更
  min_size     = 1
}
```

1. **Fargateの活用**

```hcl
# 本番ワークロードはマネージドノードグループ
# バッチ処理やCI/CDはFargate Profile
resource "aws_eks_fargate_profile" "batch" {
  cluster_name           = aws_eks_cluster.main.name
  fargate_profile_name   = "batch-profile"
  pod_execution_role_arn = aws_iam_role.eks_fargate_profile.arn
  subnet_ids             = aws_subnet.private[*].id

  selector {
    namespace = "batch"
  }
}
```

1. **クラスターオートスケーラーの導入**

夜間や週末にノード数を自動的に削減できます。

```bash
# Cluster Autoscalerのインストール
kubectl apply -f https://raw.githubusercontent.com/kubernetes/autoscaler/master/cluster-autoscaler/cloudprovider/aws/examples/cluster-autoscaler-autodiscover.yaml
```

### 4.8.9 削除失敗時の最終手段

すべての方法を試しても削除できない場合の最終手段です。

```bash
# 1. Terraformの状態から強制削除（非推奨）
terraform state rm aws_eks_cluster.main
terraform state rm aws_eks_node_group.main

# 2. AWS CLIで直接削除
aws eks delete-nodegroup \
  --cluster-name my-eks-cluster \
  --nodegroup-name my-node-group \
  --region ap-northeast-1

aws eks delete-cluster \
  --name my-eks-cluster \
  --region ap-northeast-1

# 3. AWSコンソールで手動削除
# 最終手段として、AWSコンソールから手動で削除
```

⚠️ **注意**：この方法を使用すると、Terraformの状態管理が壊れます。クリーンな状態から再構築することを推奨します。

---

## まとめ

第4章では以下の内容を学習しました。

- Kubernetesの基礎概念とEKSの利点
- ECSとEKSの使い分け
- kubectlのインストールと設定
- EKSクラスターとノードグループの作成
- kubeconfigの設定とクラスター接続
- EKSアドオンの管理
- Fargate Profileの設定
- **リソースの削除方法とエラー対処**
- **コスト削減のベストプラクティス**

次の第5章では、本番環境を想定した設計パターンとベストプラクティスを学習します。
