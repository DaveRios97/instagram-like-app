#!/bin/bash

# Forzar la carga de variables locales si el archivo existe
if [ -f "./setup-env.sh" ]; then
    source ./setup-env.sh
fi

aws_cmd() {
    aws --endpoint-url=http://localhost:4566 "$@"
}

echo "👥 [IAM] Configurando Roles y Políticas de Seguridad..."

# Políticas de confianza (Trust Policies) inline para permitir que los servicios asuman el rol
TRUST_EC2='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
TRUST_LAMBDA='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}'

# ---------------------------------------------------------
# 1. Configurar Rol para el Backend (Simulación EC2)
# ---------------------------------------------------------
BACKEND_ROLE_ARN=$(aws_cmd iam get-role --role-name "instagram-backend-role" 2>/dev/null | jq -r '.Role.Arn // empty')

if [ -z "$BACKEND_ROLE_ARN" ]; then
    echo "➕ Creando rol: instagram-backend-role..."
    BACKEND_ROLE_ARN=$(aws_cmd iam create-role --role-name "instagram-backend-role" --assume-role-policy-document "$TRUST_EC2" | jq -r '.Role.Arn')
else
    echo "✅ El rol instagram-backend-role ya existe."
fi

echo "📝 Aplicando política ec2-policy.json al rol del Backend..."
aws_cmd iam put-role-policy --role-name "instagram-backend-role" --policy-name "BackendAccessPolicy" --policy-document file://iam-policies/ec2-policy.json

# Evitar duplicados en el archivo .env.infra limpiando registros viejos del mismo rol
sed -i '' '/BACKEND_ROLE_ARN/d' .env.infra 2>/dev/null || sed -i '/BACKEND_ROLE_ARN/d' .env.infra 2>/dev/null
echo "BACKEND_ROLE_ARN=$BACKEND_ROLE_ARN" >> .env.infra


# ---------------------------------------------------------
# 2. Configurar Rol para el Trabajador Asíncrono (Lambda)
# ---------------------------------------------------------
LAMBDA_ROLE_ARN=$(aws_cmd iam get-role --role-name "instagram-lambda-role" 2>/dev/null | jq -r '.Role.Arn // empty')

if [ -z "$LAMBDA_ROLE_ARN" ]; then
    echo "➕ Creando rol: instagram-lambda-role..."
    LAMBDA_ROLE_ARN=$(aws_cmd iam create-role --role-name "instagram-lambda-role" --assume-role-policy-document "$TRUST_LAMBDA" | jq -r '.Role.Arn')
else
    echo "✅ El rol instagram-lambda-role ya existe."
fi

echo "📝 Aplicando política lambda-policy.json al rol de la Lambda..."
aws_cmd iam put-role-policy --role-name "instagram-lambda-role" --policy-name "LambdaAccessPolicy" --policy-document file://iam-policies/lambda-policy.json

# Limpiar registros viejos del mismo rol en .env.infra
sed -i '' '/LAMBDA_ROLE_ARN/d' .env.infra 2>/dev/null || sed -i '/LAMBDA_ROLE_ARN/d' .env.infra 2>/dev/null
echo "LAMBDA_ROLE_ARN=$LAMBDA_ROLE_ARN" >> .env.infra


echo "🏁 [Fase 1 - Completada con Éxito] Estructura actual de .env.infra:"
cat .env.infra