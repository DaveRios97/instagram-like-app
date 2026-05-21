#!/bin/bash

# 1. Forzar la carga de variables locales si el archivo existe
if [ -f "./setup-env.sh" ]; then
    source ./setup-env.sh
fi

# 2. Definir comando explícito para el script (evita el problema del alias)
aws_cmd() {
    aws --endpoint-url=http://localhost:4566 "$@"
}

echo "🔍 Buscando si la VPC para Floci ya existe..."

# Validar e Idempotencia de la VPC
EXISTING_VPC=$(aws_cmd ec2 describe-vpcs --filters "Name=cidr,Values=10.0.0.0/16" | jq -r '.Vpcs[0].VpcId // empty')

if [ -z "$EXISTING_VPC" ]; then
    echo "➕ Creando nueva VPC (10.0.0.0/16)..."
    VPC_ID=$(aws_cmd ec2 create-vpc --cidr-block 10.0.0.0/16 | jq -r '.Vpc.VpcId')
else
    echo "✅ La VPC ya existe con el ID: $EXISTING_VPC"
    VPC_ID=$EXISTING_VPC
fi

# Guardar o inicializar el archivo temporal de infraestructura
echo "VPC_ID=$VPC_ID" > .env.infra

# Función interna para crear subredes de forma idempotente (Mejorada para Floci)
create_subnet_idempotent() {
    local cidr=$1
    local name=$2
    local var_name=$3

    # Traemos todas las subredes de la VPC y dejamos que JQ filtre estrictamente por el CIDR block
    local existing_subnet=$(aws_cmd ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC_ID" | jq -r --arg cidr "$cidr" '.Subnets[] | select(.CidrBlock==$cidr) | .SubnetId // empty' | head -n 1)

    if [ -z "$existing_subnet" ]; then
        echo "➕ Creando Subred $name ($cidr)..."
        local subnet_id=$(aws_cmd ec2 create-subnet --vpc-id $VPC_ID --cidr-block $cidr | jq -r '.Subnet.SubnetId')
        aws_cmd ec2 create-tags --resources $subnet_id --tags "Key=Name,Value=$name" > /dev/null
    else
        echo "✅ La Subred $name ($cidr) ya existe con el ID: $existing_subnet"
        local subnet_id=$existing_subnet
    fi

    echo "${var_name}=${subnet_id}" >> .env.infra
}

# Aprovisionamiento de las 3 Subredes Lógicas
create_subnet_idempotent "10.0.1.0/24" "Subnet-Publica-ALB" "SUBNET_PUBLIC"
create_subnet_idempotent "10.0.2.0/24" "Subnet-Privada-Backend" "SUBNET_PRIVATE"
create_subnet_idempotent "10.0.3.0/24" "Subnet-Privada-Datos" "SUBNET_DATA"

echo "🏁 Configuración de red finalizada. IDs guardados en .env.infra"
cat .env.infra


# ==========================================
# 3. Aprovisionamiento de Security Groups (Firewalls)
# ==========================================

echo "🔒 Configurando Security Groups..."

# --- SG ALB ---
SG_ALB_ID=$(aws_cmd ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC_ID" "Name=group-name,Values=SG-ALB" | jq -r '.SecurityGroups[0].GroupId // empty')
if [ -z "$SG_ALB_ID" ]; then
    echo "➕ Creando SG-ALB..."
    SG_ALB_ID=$(aws_cmd ec2 create-security-group --group-name "SG-ALB" --description "Security Group para el ALB" --vpc-id $VPC_ID | jq -r '.GroupId')
    # Permitir tráfico público en puerto 80
    aws_cmd ec2 authorize-security-group-ingress --group-id $SG_ALB_ID --protocol tcp --port 80 --cidr 0.0.0.0/0 > /dev/null
else
    echo "✅ SG-ALB ya existe con el ID: $SG_ALB_ID"
fi
echo "SG_ALB=$SG_ALB_ID" >> .env.infra

# --- SG BACKEND ---
SG_BACKEND_ID=$(aws_cmd ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC_ID" "Name=group-name,Values=SG-Backend" | jq -r '.SecurityGroups[0].GroupId // empty')
if [ -z "$SG_BACKEND_ID" ]; then
    echo "➕ Creando SG-Backend..."
    SG_BACKEND_ID=$(aws_cmd ec2 create-security-group --group-name "SG-Backend" --description "Security Group para el Backend" --vpc-id $VPC_ID | jq -r '.GroupId')
    # Permitir tráfico SÓLO si proviene del SG del ALB
    aws_cmd ec2 authorize-security-group-ingress --group-id $SG_BACKEND_ID --protocol tcp --port 80 --source-group $SG_ALB_ID > /dev/null
else
    echo "✅ SG-Backend ya existe con el ID: $SG_BACKEND_ID"
fi
echo "SG_BACKEND=$SG_BACKEND_ID" >> .env.infra

# --- SG DATABASE ---
SG_DATABASE_ID=$(aws_cmd ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC_ID" "Name=group-name,Values=SG-Database" | jq -r '.SecurityGroups[0].GroupId // empty')
if [ -z "$SG_DATABASE_ID" ]; then
    echo "➕ Creando SG-Database..."
    SG_DATABASE_ID=$(aws_cmd ec2 create-security-group --group-name "SG-Database" --description "Security Group para la Base de Datos" --vpc-id $VPC_ID | jq -r '.GroupId')
    # Permitir tráfico en puerto 5432 SÓLO si proviene del SG del Backend
    aws_cmd ec2 authorize-security-group-ingress --group-id $SG_DATABASE_ID --protocol tcp --port 5432 --source-group $SG_BACKEND_ID > /dev/null
else
    echo "✅ SG-Database ya existe con el ID: $SG_DATABASE_ID"
fi
echo "SG_DATABASE=$SG_DATABASE_ID" >> .env.infra

echo "🏁 [Fase 1 - Red Completa] Resumen actualizado de .env.infra:"
cat .env.infra