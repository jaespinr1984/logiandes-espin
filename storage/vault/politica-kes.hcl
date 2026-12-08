path "kv/logiandes/*" {
  capabilities = ["create", "read", "delete", "list"]
}

path "kv/logiandes" {
  capabilities = ["list"]
}
