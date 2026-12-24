# Retail Store Microservices trên Amazon EKS

![AWS Region](https://img.shields.io/badge/AWS-ap--southeast--1-FF9900?logo=amazonaws&logoColor=white)
![Amazon EKS](https://img.shields.io/badge/Amazon_EKS-1.36-326CE5?logo=kubernetes&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-1.17.1-7B42BC?logo=terraform&logoColor=white)
![Ansible](https://img.shields.io/badge/Ansible-OIDC_%2F_WSL2-EE0000?logo=ansible&logoColor=white)
![Argo CD](https://img.shields.io/badge/GitOps-Argo_CD_%2B_Rollouts-EF7B4D?logo=argo&logoColor=white)
![CI/CD](https://img.shields.io/badge/CI%2FCD-GitHub_Actions-2088FF?logo=githubactions&logoColor=white)

Đồ án triển khai ứng dụng thương mại điện tử **Retail Store** gồm 5 microservices trên **Amazon EKS 1.36** tại khu vực `ap-southeast-1` (Singapore), tự động hóa toàn bộ vòng đời DevOps từ CI, kiểm thử bảo mật, ký nguồn gốc image (SLSA Provenance), Infrastructure as Code (Terraform + CloudFormation), cấu hình backend bằng Ansible, bàn giao GitOps (Argo CD + External Secrets + Argo Rollouts Blue/Green) cho tới giám sát tập trung (Prometheus, Grafana, Loki, Alloy).

- **Kho mã nguồn chính (Source Repo):** [hoi3dkhoiche-byte/DevOps-retails-shop](https://github.com/hoi3dkhoiche-byte/DevOps-retails-shop)
- **Kho GitOps liên kết (GitOps Repo):** [hoi3dkhoiche-byte/DevOps-retails-shop-gitops](https://github.com/hoi3dkhoiche-byte/DevOps-retails-shop-gitops)
- **Image Registry (Docker Hub):** `docker.io/hmannnguye/devops-retails-shop` (`ui`, `catalog`, `cart`, `checkout`, `orders`)
- **Cấu hình dự án tập trung:** [`project.yaml`](project.yaml)

---

## Mục lục

1. [Hình ảnh giao diện Web (Storefront)](#1-hình-ảnh-giao-diện-web-storefront)
2. [Kiến trúc hệ thống & Quy trình DevOps](#2-kiến-trúc-hệ-thống--quy-trình-devops)
3. [Chi tiết các thành phần đồ án](#3-chi-tiết-các-thành-phần-đồ-án)
4. [Cấu trúc thư mục](#4-cấu-trúc-thư-mục)
5. [Hướng dẫn khởi chạy](#5-hướng-dẫn-khởi-chạy)
6. [Hình ảnh minh chứng vận hành (CI/CD, GitOps, Giám sát & AWS)](#6-hình-ảnh-minh-chứng-vận-hành)
7. [Kiểm thử, bảo trì & dọn tài nguyên](#7-kiểm-thử-bảo-trì--dọn-tài-nguyên)

---

## 1. Hình ảnh giao diện Web (Storefront)

Ứng dụng web **Retail Store ("Secret Shop")** được triển khai thực tế sau **2 Internet-facing ALB** tách biệt cho môi trường `dev` (`retail-dev`) và `prod` (`retail-prod`), kết nối đầy đủ 5 microservices và 4 dịch vụ dữ liệu riêng tư trên AWS:

| Trang chủ (Home) | Danh mục & Tìm kiếm (Catalog / OpenSearch) | Giỏ hàng & Đặt mua (Cart / Checkout) |
| :---: | :---: | :---: |
| ![Trang chủ Retail Store](assets/screenshots/storefront_home.png) | ![Danh mục sản phẩm](assets/screenshots/storefront_catalog.png) | ![Giỏ hàng và Checkout](assets/screenshots/storefront_cart.png) |
| Giao diện chính phục vụ qua `ui` (Spring Boot / Thymeleaf), hiển thị sản phẩm nổi bật từ `catalog`. | Lọc theo danh mục và tìm kiếm toàn văn qua **Amazon OpenSearch 3.3** (`RETAIL_UI_SEARCH_ENABLED=true`). | Lưu giỏ hàng trên **RDS MySQL 8.4** (`cart`), điều phối thanh toán qua **Redis 7.1** (`checkout`) và gửi sự kiện đơn hàng qua **RabbitMQ 4.2** (`orders`). |

> Giao diện web sử dụng ảnh sản phẩm và banner tích hợp sẵn tại `retail-store-sample-app/src/ui/src/main/resources/static/assets/img/`.

---

## 2. Kiến trúc hệ thống & Quy trình DevOps

### 2.1. Kiến trúc hạ tầng AWS

![Kiến trúc hạ tầng AWS - Retail Store trên Amazon EKS](assets/diagrams/arch_aws_infra.png)

> Sơ đồ trên minh họa cấu hình triển khai thực tế bằng profile **`lab`** (3 node `m7i-flex.large` cho `management`/`dev`/`prod`, `db.t4g.micro`, MQ `SINGLE_INSTANCE`, OpenSearch `10 GiB`). Mã nguồn Terraform mặc định hỗ trợ song song cả profile **`architecture`** đầy đủ (xem bảng so sánh ở mục [3.3](#33-tài-nguyên-aws--hai-profile-lab-vs-architecture)).

### 2.2. Quy trình DevOps End-to-End

![Quy trình DevOps End-to-End](assets/diagrams/arch_devops_workflow.png)

Luồng chuyển giao được tách bạch rõ ràng giữa 4 giai đoạn:
1. **CI & Chuỗi cung ứng (`ci.yml`):** Kiểm tra hợp đồng CI, định dạng, build/test chọn lọc theo Nx, build 5 image `linux/amd64` một lần duy nhất, chạy E2E (Compose, Search, Kind), quét lỗ hổng Trivy (+ xuất SARIF), đẩy Docker Hub và ký **SLSA Build Provenance Attestations** gắn với `@sha256` digest bất biến.
2. **Hạ tầng dưới dạng mã (`terraform.yml`):** Kiểm thử offline + fixture RabbitMQ/OpenSearch thật, xác thực GitHub OIDC không dùng static key, preflight API AWS, lưu **Saved Plan** kèm SHA256 và tạm dừng phê duyệt ở GitHub Environment `terraform-apply` trước khi tạo 4 module Terraform + stack CloudFormation lồng bên trong.
3. **Tự động hóa vận hành (`ansible.yml` / WSL2):** Nhận artifact `deployment-context` (outputs đã allowlist), mở tạm IP `/32` của runner lên EKS endpoint và khôi phục khi kết thúc (`if: always()`), khởi tạo Secrets Manager, chạy EKS Job cấu hình DB/user/ACL cho backend, chuẩn bị cấu hình GitOps và chạy kiểm chứng `verify.yml`.
4. **GitOps & Giám sát (`gitops.yml` + Argo CD):** Tạo PR tự động cập nhật digest `@sha256` cho môi trường `dev` bằng **GitHub App installation token** ngắn hạn; môi trường `prod` chỉ được promote thủ công từ một commit `dev` đã nghiệm thu. Argo CD đồng bộ App-of-Apps, ESO kéo secrets từ AWS Secrets Manager, Argo Rollouts thực hiện Blue/Green, Prometheus/Grafana/Alertmanager và Loki/Alloy giám sát toàn cụm.

---

## 3. Chi tiết các thành phần đồ án

### 3.1. 5 Microservices ứng dụng (`retail-store-sample-app/src/`)

| Dịch vụ | Công nghệ & Phiên bản | Vai trò | Backend dữ liệu / Giao tiếp | Cổng container | Docker Hub Image |
| :--- | :--- | :--- | :--- | :---: | :--- |
| **`ui`** | Java 21 / Spring Boot `4.0.9` | Giao diện web (Storefront), trang thông tin & topology | Gọi REST tới 4 dịch vụ còn lại | `8080` *(local host: `8888`)* | `hmannnguye/devops-retails-shop` |
| **`catalog`** | Go `1.26` / Gin `v1.10.1` | API danh mục sản phẩm & tìm kiếm | RDS MySQL `8.4.11` + OpenSearch `3.3` | `8080` | `hmannnguye/devops-retails-shop-catalog` |
| **`cart`** | Java 21 / Spring Boot `4.0.9` | API quản lý giỏ hàng người dùng | RDS MySQL `8.4.11` | `8080` | `hmannnguye/devops-retails-shop-cart` |
| **`checkout`** | TypeScript / NestJS `11` (`ioredis 5.9.2`) | Điều phối quy trình thanh toán | ElastiCache Redis `7.1` + gọi `orders` | `8080` | `hmannnguye/devops-retails-shop-checkout` |
| **`orders`** | Java 21 / Spring Boot `4.0.9` (`rabbit-amqp-client 5.36.0`) | Tạo & lưu trữ đơn hàng, phát sự kiện | RDS MySQL `8.4.11` + Amazon MQ RabbitMQ `4.2` | `8080` | `hmannnguye/devops-retails-shop-orders` |

Tất cả 5 dịch vụ đều tích hợp sẵn **Prometheus metrics** và **OpenTelemetry OTLP tracing**, kèm Helm chart riêng trong `retail-store-sample-app/src/<service>/chart/`.

### 3.2. Thiết kế mạng VPC & Phân tầng bảo mật (`infra/modules/vpc/`)

VPC `retail-lab` sử dụng dải **`10.0.0.0/16`**, chia 3 tầng mạng trên 3 Availability Zones (`ap-southeast-1a`, `1b`, `1c`):

| Tầng mạng | Tên Subnet | AZ | CIDR | Định tuyến (Route Table) | Thành phần đặt bên trong |
| :--- | :--- | :---: | :--- | :--- | :--- |
| **Public (DMZ)** | `retail-public-0` / `1` / `2` | `1a`, `1b`, `1c` | `10.0.10.0/24`<br>`10.0.20.0/24`<br>`10.0.30.0/24` | `0.0.0.0/0` → **Internet Gateway** | NAT Gateway + EIP (tại `1a`), 2× Internet-facing ALB (`dev`, `prod`) |
| **Private App (EKS)** | `retail-app-0` / `1` / `2` | `1a`, `1b`, `1c` | `10.0.40.0/22`<br>`10.0.60.0/22`<br>`10.0.80.0/22` | `0.0.0.0/0` → **NAT Gateway**<br>`S3` → **Gateway Endpoint** | EKS Worker Nodes (`management`, `dev`, `prod`) & Pod ENIs |
| **Private Data (Isolated)** | `retail-data-0` / `1` / `2` | `1a`, `1b`, `1c` | `10.0.100.0/24`<br>`10.0.110.0/24`<br>`10.0.120.0/24` | Chỉ **Local VPC** (`10.0.0.0/16`) | RDS MySQL, OpenSearch, ElastiCache Redis, Amazon MQ |

Các biện pháp cô lập mạng chính:
- **S3 Gateway VPC Endpoint** (`com.amazonaws.ap-southeast-1.s3`) gắn vào route table tầng App giúp Loki, Velero và layer ECR đi thẳng tới S3 nội bộ, không tốn phí truyền dữ liệu qua NAT Gateway.
- **Security Group theo vai trò:** `mysql` (`3306`), `redis` (`6379`), `search` (`443`) chỉ nhận kết nối từ node SG; riêng **RabbitMQ (`5671` AMQPS)** chỉ nhận từ **Security Group của riêng Orders Pods** (`retail-orders-pods-*` qua VPC CNI Pod ENI).
- **Private Data Subnets** hoàn toàn không có đường ra Internet.
- **EKS API Endpoint** giới hạn truy cập công cộng theo danh sách IPv4 `/32` của quản trị viên (`admin_cidrs`), tắt `bootstrap_cluster_creator_admin_permissions`, xác thực qua **EKS Access Entry (`API`)**.

### 3.3. Tài nguyên AWS & Hai profile (`lab` vs `architecture`)

Mã nguồn trong [`infra/retail-lab/variables.tf`](infra/retail-lab/variables.tf) định nghĩa 2 profile triển khai:

| Thành phần | Profile `lab` *(tối ưu chi phí / Free-plan)* | Profile `architecture` *(mặc định đầy đủ)* |
| :--- | :--- | :--- |
| **Node group `management`** | `m7i-flex.large`, max `1`, đĩa `30 GiB` gp3 mã hóa (`1a`) | `m6i.xlarge`, max `2`, đĩa `80 GiB` gp3 mã hóa (`1a`) |
| **Node group `dev`** | `m7i-flex.large`, max `1`, đĩa `30 GiB` gp3 (`1a/1b/1c`) | `m6i.large`, max `2`, đĩa `50 GiB` gp3 (`1a/1b/1c`) |
| **Node group `prod`** | `m7i-flex.large`, max `1`, đĩa `30 GiB` gp3 (`1a/1b/1c`) *(tắt được qua `deploy_production_node_group=false`)* | `m6i.large`, max `3`, đĩa `50 GiB` gp3 (`1a/1b/1c`) |
| **VPC CNI Add-on** | Bật `ENABLE_POD_ENI`, NetworkPolicy & `ENABLE_PREFIX_DELEGATION` | Bật `ENABLE_POD_ENI` & NetworkPolicy |
| **Amazon RDS MySQL `8.4.11`** | `db.t4g.micro`, `20 GiB` gp3, Single-AZ, backup `1` ngày, `deletion_protection=false`, bắt buộc SSL (`require_secure_transport=ON`) | `db.t4g.small`, `30 GiB` gp3 (autoscale tới `100 GiB`), backup `7` ngày, `deletion_protection=true`, final snapshot |
| **Amazon MQ (RabbitMQ `4.2`)** | `mq.m7g.medium`, `SINGLE_INSTANCE` (1 AZ) | `mq.m7g.large`, `CLUSTER_MULTI_AZ` (3 AZ) |
| **Amazon ElastiCache (Redis `7.1`)** | `cache.t4g.small`, 1 node, TLS bắt buộc, mã hóa at-rest, user ACL riêng (`checkout-dev`, `checkout-prod`, tắt `default`), snapshot `7` ngày | Giống profile `lab` |
| **Amazon OpenSearch `3.3`** | `r8g.medium.search`, 1 node, `10 GiB` gp3, HTTPS TLS ≥ 1.2, Fine-Grained Access Control | Giống profile `lab`, dung lượng `50 GiB` gp3 |
| **Secrets Manager recovery** | `0` ngày (cho 17 secret do Terraform quản lý) | `7` ngày |
| **Amazon S3** | Bucket logs (`retail-lab-<account>-logs`), bucket backup (`retail-lab-<account>-backup`), bucket state (`manhnguyen1131`, bật versioning + encryption + block public) | Giống profile `lab` |

> **Lưu ý về mật khẩu:** RabbitMQ, Redis và OpenSearch được triển khai qua `aws_cloudformation_stack.managed_backends` sử dụng dynamic reference `{{resolve:secretsmanager:...}}` phía server. Giá trị mật khẩu **không bao giờ** xuất hiện trong biến Terraform, file plan, output hay state.

### 3.4. Bảo mật, IAM, OIDC & Supply Chain

- **Không dùng AWS static keys trong GitHub Actions:** Cả `terraform.yml` và `ansible.yml` đều xác thực qua **GitHub Actions OIDC** (`id-token: write`) tới IAM role có `sub` cố định theo repo/nhánh.
- **Permissions Boundary bắt buộc:** Tất cả EKS control plane, worker node và **12 IRSA workload roles** đều bị khóa trần quyền bởi policy `retail-lab-workload-boundary` do admin sở hữu riêng ngoài Terraform root.
- **12 IRSA Workload Roles (`infra/modules/iam-irsa/main.tf`):** `ebs-csi`, `lb` (AWS Load Balancer Controller), `autoscaler`, `rollouts`, `eso-dev`, `eso-prod`, `eso-monitoring`, `eso-argocd`, `grafana`, `loki`, `velero`, `bootstrap`.
- **21 Secrets Manager secrets (+ 1 RDS master secret do AWS quản lý):**
  - `4` platform secrets tạo trước Terraform (`/retail/platform/{mq/admin, search/admin, redis/dev, redis/prod}`).
  - `12` application secrets (`/retail/{dev,prod}/{catalog/mysql, cart/mysql, orders/mysql, checkout/redis, orders/rabbitmq, catalog/opensearch}`).
  - `5` monitoring/Argo CD secrets (`/retail/platform/{grafana/admin, alertmanager/config, argocd/admin, argocd/redis, argocd/repositories}`).
- **3 GitHub Environments có protection rules:** `terraform-apply`, `terraform-destroy`, `eks-ops`.
- **GitHub App cho GitOps:** `gitops.yml` ưu tiên cấp token ngắn hạn từ GitHub App (`GITOPS_APP_ID` + `GITOPS_APP_PRIVATE_KEY`) chỉ có quyền trên `DevOps-retails-shop-gitops` (hỗ trợ fallback PAT `GITOPS_TOKEN`).
- **Toàn vẹn image:** Chỉ deploy theo digest `@sha256`, quét Trivy + tải SARIF lên GitHub Security, ký **SLSA Provenance** qua `actions/attest-build-provenance`.

### 3.5. Nền tảng GitOps & Giám sát (trên node `management`)

| Công cụ | Vai trò |
| :--- | :--- |
| **Argo CD** | Triển khai mô hình **App-of-Apps** (`retail-root`) quản lý toàn bộ platform và 2 môi trường ứng dụng (`retail-dev`, `retail-prod`). |
| **External Secrets Operator (ESO)** | Đồng bộ tự động credentials từ AWS Secrets Manager vào Kubernetes Secret theo từng namespace qua IRSA. |
| **Argo Rollouts** | Chiến lược **Blue/Green** cho `ui` (`ui-active`, `ui-preview`) ở cả `dev` (tự động) và `prod` (chuyển thủ công). |
| **AWS Load Balancer Controller** | Tự động cấp phát 2 Internet-facing ALB (`target-type: ip`) cho `retail-dev` và `retail-prod`. |
| **metrics-server & cluster-autoscaler** | Thu thập tài nguyên CPU/RAM và tự động co giãn EKS Node Groups theo nhãn `k8s.io/cluster-autoscaler/enabled`. |
| **kube-prometheus-stack** | **Prometheus**, **Grafana** (dashboard Kubernetes + CloudWatch qua IRSA) và **Alertmanager**. |
| **Loki & Grafana Alloy** | Thu thập log container từ cụm và lưu trữ dài hạn lên Amazon S3 qua S3 Gateway Endpoint. |
| **Velero** | Sao lưu và phục hồi tài nguyên cụm Kubernetes lên bucket S3 backup. |
| **EBS CSI Driver** | Cấp phát PersistentVolume gp3 cho các thành phần platform cần lưu trữ bền vững. |

### 3.6. Các GitHub Actions Workflows & Ansible Playbooks

#### Workflows (`.github/workflows/`)

| Workflow | Trigger | Chức năng chính |
| :--- | :--- | :--- |
| [`ci.yml`](.github/workflows/ci.yml) — **Retail CI** | PR / push `main` / manual | `plan` → `style` + `source-*` (5 services) → `images` → `e2e-{compose,search,kind}` + `scan` (Trivy SARIF) → `ci-required` → `publish` (Docker Hub + SLSA Attestations) |
| [`gitops.yml`](.github/workflows/gitops.yml) — **Retail GitOps** | Sau `Retail CI` xanh / manual | `dev-pr`: tự động mở PR cập nhật 5 digest `@sha256` sang kho GitOps. `prod-pr`: promote thủ công đúng commit `expected_dev_commit` đã nghiệm thu ở `dev`. |
| [`terraform.yml`](.github/workflows/terraform.yml) — **Retail Terraform** | Thay đổi `infra/**`, `scripts/infra/**` / manual | `validate` (fmt, validate, native mock tests, unit tests, crypto/dependency smoke, fixture RabbitMQ+OpenSearch thật) → `plan` / `plan-and-apply` / `apply` / `destroy-plan` / `destroy-apply` / `destroy-plan-and-apply` |
| [`ansible.yml`](.github/workflows/ansible.yml) — **Retail Ansible** | Thay đổi `ansible/**`, `scripts/infra/**` / manual | `ansible-validate` (pytest/unittest helpers, ansible-lint, syntax-check, offline preflight) → `ansible-operate` (`init-platform`, `bootstrap-backends`, `verify`, `rotate-credentials`) qua Environment `eks-ops` |

#### Ansible Playbooks (`ansible/`)

| Playbook | Mục đích |
| :--- | :--- |
| `preflight.yml` | Kiểm tra offline/account/cluster trước khi thực thi. |
| `init-platform.yml` | Khởi tạo 4 platform secrets trong AWS Secrets Manager trước khi chạy Terraform. |
| `bootstrap-backends.yml` | Triển khai EKS Job (qua IRSA `retail-lab-bootstrap`) tạo DB, user, vhost, ACL và index cho MySQL, RabbitMQ, Redis, OpenSearch. |
| `prepare-gitops.yml` | Sinh bản candidate `config.yaml` từ `terraform-outputs.json` đã xác minh checksum. |
| `bootstrap-argocd.yml` | Cài đặt External Secrets Operator và Argo CD root app từ cấu hình GitOps. |
| `verify.yml` | Kiểm chứng read-only toàn cụm: node, pod, digest image thực tế, ESO, ALB HTTP `200`, trạng thái Argo CD. |
| `verify-operations.yml` | Kiểm tra monitoring targets, alerting và bằng chứng backup. |
| `rotate-credentials.yml` | Lập kế hoạch hoặc thực thi xoay vòng mật khẩu ứng dụng có kiểm soát. |
| `restore-drill.yml` | Lập kế hoạch hoặc diễn tập khôi phục dữ liệu từ backup (RDS/Velero). |

---

## 4. Cấu trúc thư mục

```text
.
├── .github/
│   ├── actions/setup-hashed-python/ # Action cài đặt Python + pip --require-hashes
│   └── workflows/                   # ci.yml, gitops.yml, terraform.yml, ansible.yml
├── assets/
│   ├── diagrams/                    # Sơ đồ kiến trúc AWS và quy trình DevOps
│   └── screenshots/                 # Ảnh web Storefront, CI/CD, Argo CD, Grafana, AWS Console
├── retail-store-sample-app/
│   ├── src/
│   │   ├── ui/                      # Java 21 / Spring Boot 4 (Web Storefront + static assets)
│   │   ├── catalog/                 # Go 1.26 / Gin (MySQL + OpenSearch)
│   │   ├── cart/                    # Java 21 / Spring Boot 4 (MySQL)
│   │   ├── checkout/                # TypeScript / NestJS 11 (Redis)
│   │   ├── orders/                  # Java 21 / Spring Boot 4 (MySQL + RabbitMQ)
│   │   └── app/                     # docker-compose.yml, helmfile.yaml, Tiltfile, mysql-init.sql
│   └── scripts/ci/                  # plan.py, checks.py, images.py, e2e.py, gate.py, static_checks.py
├── infra/
│   ├── modules/                     # 4 module tái sử dụng: vpc, eks, managed-backends, iam-irsa
│   └── retail-lab/                  # Root module, policies/, tests/*.tftest.hcl, backend.hcl.example
├── ansible/
│   ├── inventory/                   # localhost.yml, group_vars/all.yml
│   ├── roles/                       # 10 roles vận hành độc lập
│   ├── helpers/ & tests/            # Guard script kiểm tra target, candidate, bootstrap & unit tests
│   └── *.yml                        # 9 playbook vận hành (preflight -> bootstrap -> verify -> rotate -> restore)
├── scripts/
│   ├── project_config.py            # Đọc cấu hình chung từ project.yaml
│   ├── setup-controller.sh          # Cài toolchain pin version cho WSL2/Linux controller
│   ├── gitops/                      # release.py (tạo PR dev/prod), accept_dev.py
│   └── infra/                       # preflight.py, render_terraform_policy.py, bootstrap_backends.py,
│                                    # resolve-addons.py, export_outputs.py, lab_teardown.py, tests...
└── project.yaml                     # Nguồn cấu hình duy nhất (region, bucket, repo, registry, services)
```

---

## 5. Hướng dẫn khởi chạy

### Cách 1: Chạy nhanh trên máy local bằng Docker Compose

**Yêu cầu:** Docker Engine / Docker Desktop (có `docker compose` v2), khuyến nghị tối thiểu 6–8 GB RAM (do chạy kèm OpenSearch).

**Linux / macOS / WSL2 (Bash):**
```bash
cd retail-store-sample-app/src/app
SEARCH_ENABLED=true docker compose up --build -d
```

**Windows (PowerShell):**
```powershell
cd retail-store-sample-app\src\app
$env:SEARCH_ENABLED = "true"
docker compose up --build -d
```

> Bỏ biến `SEARCH_ENABLED=true` nếu muốn chạy không bật tìm kiếm OpenSearch để nhẹ RAM hơn.

Chờ các container báo `healthy` (`docker compose ps`), sau đó mở trình duyệt:
- **Web Storefront (`ui`):** `http://localhost:8888`

Dừng và dọn container + volume local:
```bash
docker compose down -v
```

*(Ngoài ra, trong `retail-store-sample-app/src/app/` còn có `helmfile.yaml` và `Tiltfile` nếu bạn muốn chạy trực tiếp trên cụm Kubernetes local như Kind/Minikube; xem thêm [`retail-store-sample-app/README.md`](retail-store-sample-app/README.md).)*

---

### Cách 2: Triển khai đầy đủ lên AWS (End-to-End)

#### Bước 1 — Chuẩn bị controller (Linux / WSL2 Ubuntu x86_64)
Cài đặt đúng phiên bản công cụ đã pin (`aws-cli 2.39.3`, `terraform 1.17.1`, `helm 3.19.0`, `kubectl 1.36.0`, Python `3.12` venv + Ansible + `kubernetes.core 6.6.0`):

```bash
bash scripts/setup-controller.sh --install
bash scripts/setup-controller.sh --check
```

#### Bước 2 — Chuẩn bị S3 Remote State bucket
Đảm bảo bucket `manhnguyen1131` (hoặc tên bucket đổi đồng bộ trong `project.yaml`) tồn tại ở `ap-southeast-1`, đã bật **Versioning**, **Encryption (AES256)** và **Block Public Access**.

#### Bước 3 — Render IAM policies, Workload Boundary & GitHub OIDC trust
```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
python3 scripts/infra/render_terraform_policy.py --account-id "$ACCOUNT_ID" --state-bucket manhnguyen1131
```
Các file JSON và `manifest.json` được xuất vào `.ci-tools/aws-bootstrap/`. Admin review, tạo policy `retail-lab-workload-boundary`, OIDC provider `token.actions.githubusercontent.com`, role `retail-lab-terraform` và attach các policy parts trong manifest.

#### Bước 4 — Khởi tạo 4 platform secrets & lấy EKS add-on builds
1. Tạo 4 platform secrets bằng Ansible (hoặc qua workflow **Retail Ansible** → `init-platform`):
   ```bash
   cd ansible
   ansible-playbook init-platform.yml -e "retail_account_id=$ACCOUNT_ID"
   ```
2. Tra cứu version add-on tương thích EKS `1.36`:
   ```bash
   python3 scripts/infra/resolve-addons.py
   ```
3. Sao chép mẫu [`infra/retail-lab/terraform.tfvars.example`](infra/retail-lab/terraform.tfvars.example) và điền đầy đủ:
   - `admin_cidrs`: IPv4 công cộng `/32` thật của bạn.
   - `admin_role_arn`, `github_oidc_provider_arn`, `terraform_policy_arn`, `terraform_additional_policy_arns`, `terraform_workload_boundary_arn`.
   - `platform_secret_arns`: 4 ARN vừa tạo ở bước 4.1.
   - `addon_versions`: 4 build pin từ bước 4.2.
   - `deployment_profile`: `"lab"` hoặc `"architecture"`.

#### Bước 5 — Cấu hình GitHub Actions Variables, Secrets & Environments
- **Variables:** `DOCKERHUB_NAMESPACE`, `TERRAFORM_ROLE_ARN`, `TERRAFORM_TFVARS_JSON`, `AWS_REGION` (`ap-southeast-1`), `TF_STATE_BUCKET`, `TF_STATE_KEY`, `GITOPS_ENABLED` (`true`), `GITOPS_APP_ID` *(ưu tiên)*, `ANSIBLE_OPERATOR_ROLE_ARN` *(tùy chọn)*.
- **Secrets:** `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`, `GITOPS_APP_PRIVATE_KEY` *(ưu tiên)* hoặc `GITOPS_TOKEN` *(fallback)*.
- **Environments:** Tạo 3 environments có rule phê duyệt/nhánh: `terraform-apply`, `terraform-destroy`, `eks-ops`.

#### Bước 6 — Chạy Terraform triển khai hạ tầng
- **Khuyến nghị (qua GitHub Actions):** Vào **Actions → Retail Terraform → Run workflow** trên nhánh `main`:
  1. Chọn `operation = plan` (hoặc `plan-and-apply` để dừng duyệt ở `terraform-apply`).
  2. Kiểm tra output diff & `plan_sha256`.
  3. Chọn `operation = apply` với đúng `plan_run_id`, `plan_attempt`, `approved_sha256`.
  4. Sau khi xong, pipeline xuất artifact `deployment-context-<run>-<attempt>` chứa `terraform-outputs.json` và `metadata.json`.
- **Chạy từ CLI local (tùy chọn):**
  ```bash
  cp infra/retail-lab/backend.hcl.example infra/retail-lab/backend.hcl
  python3 scripts/infra/preflight.py --tfvars infra/retail-lab/terraform.tfvars.json
  terraform -chdir=infra/retail-lab init -backend-config=backend.hcl
  terraform -chdir=infra/retail-lab plan -out=terraform.tfplan
  terraform -chdir=infra/retail-lab apply terraform.tfplan
  ```

#### Bước 7 — Khởi tạo Backend & Bootstrap GitOps bằng Ansible
Tải artifact `deployment-context` vào `.ci-tools/ansible/` (hoặc chạy trực tiếp qua **Actions → Retail Ansible** với `terraform_run_id` & `terraform_attempt`):

```bash
cd ansible
ansible-playbook bootstrap-backends.yml -e "retail_account_id=$ACCOUNT_ID"
ansible-playbook prepare-gitops.yml -e "retail_account_id=$ACCOUNT_ID"
ansible-playbook bootstrap-argocd.yml -e "retail_account_id=$ACCOUNT_ID"
ansible-playbook verify.yml -e "retail_account_id=$ACCOUNT_ID"
```

Lấy URL truy cập Web Storefront của 2 môi trường sau khi ALB sẵn sàng:
```bash
kubectl get ingress -n retail-dev
kubectl get ingress -n retail-prod
```

#### Bước 8 — Phát hành ứng dụng qua CI & GitOps
- **Môi trường `dev`:** Push code lên `main` → **Retail CI** build/test/scan/publish + SLSA Attest → **Retail GitOps** tự động mở PR cập nhật 5 digest `@sha256` bên kho GitOps → Review & Merge PR → Argo CD tự động đồng bộ `retail-dev`.
- **Môi trường `prod`:** Vào **Actions → Retail GitOps → Run workflow**, nhập `expected_dev_commit` (commit SHA đã nghiệm thu trên `dev`) → Review & Merge PR promote → Argo CD đồng bộ `retail-prod`.

---

## 6. Hình ảnh minh chứng vận hành

### CI/CD, GitOps, Giám sát & Kiểm chứng

| Retail CI (14/14 jobs xanh) | SLSA Build Provenance Attestations (5 images) |
| :---: | :---: |
| ![Retail CI Workflow](assets/screenshots/github_ci_workflow.png) | ![GitHub SLSA Attestations](assets/screenshots/github_attestations.png) |

| Retail Terraform (Validate + Apply) | GitOps PR cập nhật digest `@sha256` tự động |
| :---: | :---: |
| ![Retail Terraform Workflow](assets/screenshots/github_terraform_workflow.png) | ![GitOps PR](assets/screenshots/github_gitops_pr.png) |

| Argo CD Applications (Synced / Healthy) | Argo Rollouts Blue/Green (`retail-dev-ui`) |
| :---: | :---: |
| ![Argo CD Apps](assets/screenshots/argocd_apps.png) | ![Argo Rollouts UI](assets/screenshots/argocd_ui_rollout.png) |

| Grafana — Kubernetes Cluster Dashboard | GitHub Environments (Protection Rules) |
| :---: | :---: |
| ![Grafana Dashboard](assets/screenshots/grafana_dashboard.png) | ![GitHub Environments](assets/screenshots/github_environments.png) |

**Bằng chứng `kubectl` + `ansible-playbook verify.yml` (`ok=49, failed=0` trên 3 node `management`/`dev`/`prod`, 2 ALB HTTP `200 OK`):**

![Ansible Verify Evidence](assets/screenshots/ansible_verify.png)

<details>
<summary><b>Xem thêm 6 ảnh xác minh trực tiếp trên AWS Console (EKS, VPC, RDS, CloudFormation, ALB, Secrets Manager)</b></summary>

| Amazon EKS 1.36 (3 Node Groups) | Amazon VPC (`10.0.0.0/16`, 9 subnets) |
| :---: | :---: |
| ![AWS EKS Cluster](assets/screenshots/aws_eks_cluster.png) | ![AWS VPC Resource Map](assets/screenshots/aws_vpc_map.png) |

| Amazon RDS MySQL `8.4.11` (KMS Encrypted) | CloudFormation `retail-lab-managed-backends` |
| :---: | :---: |
| ![AWS RDS MySQL](assets/screenshots/aws_rds_mysql.png) | ![AWS CloudFormation Stack](assets/screenshots/aws_cfn_stack.png) |

| 2× Internet-facing ALB (`dev` & `prod`) | AWS Secrets Manager (per-env & platform) |
| :---: | :---: |
| ![AWS ALB](assets/screenshots/aws_alb.png) | ![AWS Secrets Manager](assets/screenshots/aws_secrets_manager.png) |

</details>

---

## 7. Kiểm thử, bảo trì & dọn tài nguyên

- **Kiểm thử Terraform offline (mock provider):**
  ```bash
  terraform -chdir=infra/retail-lab fmt -check -recursive
  terraform -chdir=infra/retail-lab init -backend=false -input=false -lockfile=readonly
  terraform -chdir=infra/retail-lab validate
  terraform -chdir=infra/retail-lab test
  ```
- **Kiểm tra unit tests hạ tầng & CI:**
  ```bash
  python3 -m unittest discover -s retail-store-sample-app/scripts/ci -p 'test_*.py' -v
  python3 -m unittest discover -s scripts/gitops -p 'test_*.py' -v
  python3 -B scripts/infra/run_tests.py --start-directory scripts/infra --name infrastructure
  ```
- **Kiểm tra vận hành, xoay vòng mật khẩu & diễn tập restore:** Dùng các playbook `verify-operations.yml`, `rotate-credentials.yml` và `restore-drill.yml` (mặc định ở chế độ chỉ đọc/lập kế hoạch cho tới khi bật cờ thực thi rõ ràng).
- **Dọn hạ tầng an toàn (Teardown giữ lại IAM & S3 State):** Chạy **Actions → Retail Terraform → Run workflow** với `operation = destroy-plan` (hoặc `destroy-plan-and-apply`), điền đúng `teardown_account_id` và `confirm_project = retail-lab`. Quy trình này **không** dùng `terraform destroy` thông thường để tránh làm mất IAM role nền và S3 remote state.

> **Lưu ý chi phí:** Khi chạy trên AWS, Amazon EKS, NAT Gateway, ALB và các managed backend (RDS, MQ, Redis, OpenSearch) đều tính phí theo giờ; hãy chạy teardown khi kết thúc buổi lab/demo.

---

*Mã nguồn ứng dụng gốc dựa trên [aws-containers/retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app) (giấy phép MIT-0), đã được mở rộng và chuẩn hóa cho đồ án NT548.*
