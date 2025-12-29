# Terraform ML Environment (Day 5)

Builds complete AWS ML workspace: VPC (10.0.0.0/16) + Subnet (10.0.1.0/24) + S3 Data Lake + IAM Role for EC2 access + EC2 t3.micro Jupyter Server with user_data install.

Uses remote S3 module (github.com/yuki19925/terraform-s3-module) and remote state (S3 backend + DynamoDB lock).

## Workflow
- terraform init/plan/apply
- Drift test: Manual S3 tag change -> plan ~ update -> apply fix
- Variable test: Change s3_bucket_name in tfvars -> plan -/+ S3 only, no destruction

## Architecture Diagram
```mermaid
graph TD
    A[AWS VPC<br/>10.0.0.0/16 + IGW/Route Table] --> B[AWS Subnet<br/>10.0.1.0/24 Public]
    B --> C[EC2 t3.micro<br/>Jupyter Server<br/>Port 8888 + IAM Profile]
    D[S3 Data Lake<br/>Bucket: ml-datalake-... + Tags] --> E[IAM Role/Policy<br/>S3 Get/Put/List]
    E --> C
    F[Remote State<br/>S3 Backend + DynamoDB Lock] --> G[Terraform<br/>main.tf + Variables + Modules]
