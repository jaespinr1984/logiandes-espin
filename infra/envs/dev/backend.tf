terraform {
  backend "s3" {
    # Configuración parcial: pasar bucket con -backend-config=backend.hcl
    key          = "logiandes/dev/infra.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
