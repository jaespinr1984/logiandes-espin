# Infraestructura base LogiAndes - Tarea 2

Ruta A: AWS con OpenTofu. La implementación crea VPC `10.0.0.0/16`, dos subredes públicas, dos privadas de aplicación, una privada de datos, ALB, bastión y dos nodos EC2 en zonas diferentes.

## Preparación

```bash
ssh-keygen -t ed25519 -f ~/.ssh/logiandes_ed25519 -C logiandes-dev
cp envs/dev/terraform.tfvars.example envs/dev/terraform.tfvars
cp envs/dev/backend.hcl.example envs/dev/backend.hcl
export AWS_PROFILE=tu-perfil
export TF_VAR_state_passphrase='frase-muy-larga-desde-un-gestor'
```

El bucket S3 del backend debe existir previamente, tener versionado y bloqueo de acceso público. OpenTofu usa `use_lockfile=true`.

## Validación y despliegue

```bash
cd infra/envs/dev
tofu init -backend-config=backend.hcl
tofu fmt -recursive -check
tofu validate
tflint --init && tflint
gitleaks detect --source ../../.. --redact
tofu plan -out=dev.tfplan
tofu apply dev.tfplan
```

## Acceso

```bash
BASTION=$(tofu output -raw bastion_public_ip)
APP=$(tofu output -json app_private_ips | jq -r '.["node-1"]')
ssh -i ~/.ssh/logiandes_ed25519 -J deploy@$BASTION deploy@$APP
```

## Prueba de falla

```bash
LB=$(tofu output -raw load_balancer_url)
../../scripts/monitor-failover.sh "$LB" evidencia-failover.log
# En otra terminal, detener node-1 de forma controlada:
aws ec2 stop-instances --instance-ids $(tofu output -json app_instance_ids | jq -r '.["node-1"]')
# Mantener monitor >= 3 min, luego:
aws ec2 start-instances --instance-ids $(tofu output -json app_instance_ids | jq -r '.["node-1"]')
python3 ../../scripts/analyze-failover.py evidencia-failover.log
```

## Destrucción para controlar costos

```bash
tofu destroy
```

No se usa NAT Gateway. El servicio de prueba depende de Python 3 incluido en Ubuntu y los nodos de aplicación no tienen ruta directa a Internet. Para cargas reales se añadirían VPC endpoints o salida NAT controlada.
