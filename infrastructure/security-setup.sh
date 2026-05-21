#!/bin/bash

# Forzar la carga de variables locales si el archivo existe
if [ -f "./setup-env.sh" ]; then
    source ./setup-env.sh
fi

aws_cmd() {
    aws --endpoint-url=http://localhost:4566 "$@"
}

echo "🔑 [KMS] Configurando Llave de Encriptación..."

# 1. Comprobar si el alias de la llave KMS ya existe para mantener la idempotencia
KMS_KEY_ID=$(aws_cmd kms list-aliases | jq -r '.Aliases[] | select(.AliasName=="alias/floci-instagram-key") | .TargetKeyId // empty')

if [ -z "$KMS_KEY_ID" ]; then
    echo "➕ Creando nueva llave maestra en KMS..."
    KMS_KEY_ID=$(aws_cmd kms create-key --description "Llave de cifrado para credenciales de Floci" | jq -r '.KeyMetadata.KeyId')
    
    # Crear un alias amigable para identificarla
    aws_cmd kms create-alias --alias-name "alias/floci-instagram-key" --target-key-id "$KMS_KEY_ID" > /dev/null
    echo "✅ Llave KMS creada con ID: $KMS_KEY_ID"
else
    echo "✅ La llave KMS ya existe (Alias: alias/floci-instagram-key) con ID: $KMS_KEY_ID"
fi

# Guardar el ID de la llave en nuestro archivo de infraestructura
echo "KMS_KEY_ID=$KMS_KEY_ID" >> .env.infra


echo "🤫 [Secrets Manager] Configurando Secreto de Base de Datos..."

# 2. Comprobar si el secreto ya existe
SECRET_ARN=$(aws_cmd secretsmanager list-secrets | jq -r '.SecretList[] | select(.Name=="floci/instagram/db-credentials") | .ARN // empty')

if [ -z "$SECRET_ARN" ]; then
    echo "➕ Creando secreto en Secrets Manager..."
    # Guardamos un JSON simulando las credenciales de administrador de Postgres
    SECRET_ARN=$(aws_cmd secretsmanager create-secret \
        --name "floci/instagram/db-credentials" \
        --description "Credenciales maestras para la base de datos PostgreSQL" \
        --kms-key-id "$KMS_KEY_ID" \
        --secret-string '{"username":"postgres_admin","password":"FlociSecurePassword2026!"}' \
        | jq -r '.ARN')
    echo "✅ Secreto guardado exitosamente."
else
    echo "✅ El secreto ya existe con el ARN: $SECRET_ARN"
fi

# Guardar el ARN del secreto en nuestro archivo de infraestructura
echo "DATABASE_SECRET_ARN=$SECRET_ARN" >> .env.infra

echo "🏁 [Fase 1 - Seguridad] Resumen actualizado de .env.infra:"
cat .env.infra