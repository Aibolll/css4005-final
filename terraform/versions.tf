# Terraform and provider versions are pinned so every `terraform init`
# (on the laptop, in CI, at the defense) downloads the same code.
terraform {
  required_version = ">= 1.9.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # State: LOCAL backend on purpose (documented in REPORT.md section 11).
  # terraform.tfstate contains generated passwords, so it is .gitignored and
  # never leaves the student's laptop. An S3 backend with locking is the
  # real-account choice; in Learner Lab the bucket would be wiped together
  # with the lab, so local state is simpler and just as safe here.
  backend "local" {
    path = "terraform.tfstate"
  }
}
