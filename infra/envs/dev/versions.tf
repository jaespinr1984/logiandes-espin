terraform {
  # OpenTofu >= 1.10: necesario para use_lockfile en el backend s3 y para el cifrado del estado.
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.70, < 7.0"
    }
  }
}

provider "aws" {
  region = var.region

  # Etiquetas en todos los recursos (riesgo R-11: costos trazables)
  default_tags {
    tags = {
      proyecto   = "logiandes"
      entorno    = "dev"
      gestionado = "opentofu"
    }
  }
}
