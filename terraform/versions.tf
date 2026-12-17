terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  # Remote state in GCS (versioned bucket from stage 1).
  # Backend blocks cannot use variables: if you added a suffix to the bucket name, change it here.
  backend "gcs" {
    bucket = "ci-abdulla-bekarys-2637-tfstate"
    prefix = "platform"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
