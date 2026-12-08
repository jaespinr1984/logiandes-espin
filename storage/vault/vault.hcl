ui            = false
disable_mlock = true

storage "raft" {
  path    = "/vault/file"
  node_id = "vault-1"
}

listener "tcp" {
  address       = "0.0.0.0:8200"
  tls_cert_file = "/certs/servidor/public.crt"
  tls_key_file  = "/certs/servidor/private.key"
  tls_min_version = "tls12"
}

api_addr     = "https://vault.datos.logiandes.local:8200"
cluster_addr = "https://vault.datos.logiandes.local:8201"
