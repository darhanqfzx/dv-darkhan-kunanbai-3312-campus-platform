terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
  }

  # State stays local and is gitignored (see .gitignore). A remote S3 backend
  # is possible, but the Learner Lab account is rebuilt often; see ADR 0004.
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.prefix
      Course    = "CSS4003"
      ManagedBy = "terraform"
    }
  }
}
