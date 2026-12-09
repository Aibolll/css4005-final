# Credentials are NOT configured here. The AWS provider reads the temporary
# Learner Lab credentials from environment variables that the student exports
# each session (AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_SESSION_TOKEN).
# They never go into files, tfvars or git.
provider "aws" {
  region = var.aws_region

  # Every taggable resource gets these tags automatically:
  # the Project tag is required by the variant (resource_prefix).
  default_tags {
    tags = {
      Project     = var.resource_prefix
      Environment = var.environment
      ManagedBy   = "terraform"
      Theme       = var.app_name
    }
  }
}
