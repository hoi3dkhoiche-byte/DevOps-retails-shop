# Retail Store Microservices trên Amazon EKS

Đồ án môn **NT548.R12 — Công nghệ DevOps và Ứng dụng** (Trường Đại học Công nghệ Thông tin — ĐHQG TP.HCM).

Hệ thống triển khai ứng dụng thương mại điện tử **Retail Store** gồm 5 microservices trên **Amazon EKS 1.36** tại `ap-southeast-1`, tự động hóa toàn bộ quy trình từ CI/CD, Infrastructure as Code, khởi tạo backend đến GitOps và giám sát.

- **Sinh viên thực hiện:** Nguyễn Đức Mạnh (MSSV: 22520849)
- **Giảng viên hướng dẫn:** ThS. Lê Anh Tuấn
- **Kho GitOps liên kết:** [DevOps-retails-shop-gitops](https://github.com/hoi3dkhoiche-byte/DevOps-retails-shop-gitops)

## Kiến trúc hệ thống

| Thành phần | Công nghệ & Cấu hình |
| --- | --- |
| Ứng dụng Microservices | `ui` (Java 21 / Spring Boot), `catalog` (Go), `cart` (Java 21 / Spring Boot), `checkout` (TypeScript / NestJS), `orders` (Java 21 / Spring Boot) |
| Hạ tầng AWS | VPC `10.0.0.0/16` (3 AZ: Public, Private App, Private Data), 2 Internet-facing ALB (`dev` & `prod`), NAT Gateway, S3 Gateway Endpoint |
| Cụm Kubernetes | Amazon EKS `1.36` với 3 nhóm node `m7i-flex.large` tách biệt theo taint/label (`management`, `dev`, `prod`) |
| Dịch vụ dữ liệu riêng tư | Amazon RDS MySQL `8.4.11`, Amazon OpenSearch `3.3`, Amazon ElastiCache Redis `7.1`, Amazon MQ RabbitMQ `4.2` |
| IaC & Bảo mật | Terraform `1.17.1` kết hợp CloudFormation lồng bên trong, S3 Remote State, GitHub Actions OIDC, IRSA, Permissions Boundary, AWS Secrets Manager |
| CI/CD & Tự động hóa | GitHub Actions (`ci.yml`, `gitops.yml`, `terraform.yml`, `ansible.yml`), Nx, Docker (`@sha256` digest), Trivy, Ansible trên WSL2 Ubuntu |
| GitOps & Giám sát | Argo CD (App-of-Apps), External Secrets Operator, Argo Rollouts (Blue/Green), AWS Load Balancer Controller, Prometheus & Grafana |

## Cấu trúc thư mục

```text
.
├── .github/workflows/       # Đường ống CI ứng dụng, bàn giao GitOps, Terraform và Ansible
├── retail-store-sample-app/ # Mã nguồn và Helm chart của 5 microservices
├── infra/retail-lab/        # Mã nguồn Terraform, CloudFormation, IAM policy và bộ test mock
├── ansible/                 # Playbook khởi tạo secret, backend EKS Job, chuẩn bị GitOps và verify
├── scripts/                 # Công cụ kiểm thử hạ tầng, preflight, teardown và phát hành GitOps
└── gitops/                  # Bản mẫu cấu hình Helm/Argo CD đồng bộ với kho GitOps
```
