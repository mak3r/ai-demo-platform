terraform {
  required_version = ">= 1.8.0"

  # State path is supplied by the Makefile: -backend-config="path=$AIDEMO_HOME/<cluster>-aws/terraform.tfstate"
  backend "local" {}

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile

  default_tags {
    tags = local.tags
  }
}
