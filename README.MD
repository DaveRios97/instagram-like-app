# 📸 Quick Start - Commands Only

## ⚙️ Fase 0: Inicialización del Entorno Local

```bash
# 1. Levantar el emulador
cd infrastructure/
docker compose up -d

# 2. Configurar el entorno (Solo la primera vez necesitas el chmod)
chmod +x setup-env.sh
source setup-env.sh

# 3. Verificar conectividad
aws-local ec2 describe-vpcs
```

---

## 🛡️ Fase 1: Red Lógica, Seguridad e Identidades (VPC & IAM)

```bash
# 1. Aprovisionamiento de Red y Security Groups
chmod +x network-setup.sh
./network-setup.sh

# 2. Configuración de Llaves KMS y Secretos Administrativos
chmod +x security-setup.sh
./security-setup.sh

# 3. Configuración de Roles y Políticas de IAM
chmod +x iam-setup.sh
./iam-setup.sh
```