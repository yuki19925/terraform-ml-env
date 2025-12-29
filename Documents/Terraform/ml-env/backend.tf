terraform {
  backend "s3" {
    bucket         = "my-terraform-state-bucket-lintingyi2025-v2"
    key            = "ml-env/terraform.tfstate"
    region         = "ap-northeast-1"
    dynamodb_table = "terraform-locks-v2"
    encrypt        = true
  }
}
