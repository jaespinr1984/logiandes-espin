# Estado remoto en S3 con bloqueo nativo (use_lockfile) y cifrado del estado (OpenTofu).
# Las credenciales de AWS NO van aquí: se toman de variables de entorno o de ~/.aws (perfil).
# El bucket se crea una sola vez con infra/bootstrap/.
terraform {
  backend "s3" {
    bucket       = "logiandes-tfstate-espin" # cambiar si el nombre ya existe en AWS
    key          = "dev/infra.tfstate"
    region       = "us-east-1"
    use_lockfile = true # bloqueo del estado
    encrypt      = true # cifrado del objeto en S3 (SSE)
  }

  # Cifrado del estado y del plan en el cliente (OpenTofu).
  # La passphrase se entrega con: export TF_VAR_state_passphrase='...'  (mín. 16 caracteres)
  encryption {
    key_provider "pbkdf2" "clave" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "cifrado" {
      keys = key_provider.pbkdf2.clave
    }
    state {
      method   = method.aes_gcm.cifrado
      enforced = true
    }
    plan {
      method   = method.aes_gcm.cifrado
      enforced = true
    }
  }
}
