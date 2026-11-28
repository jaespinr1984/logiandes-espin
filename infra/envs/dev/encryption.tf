terraform {
  encryption {
    key_provider "pbkdf2" "state_key" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "state_method" {
      keys = key_provider.pbkdf2.state_key
    }
    state { method = method.aes_gcm.state_method; enforced = true }
    plan  { method = method.aes_gcm.state_method; enforced = true }
  }
}
