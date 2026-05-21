#!/bin/bash

# Variables de entorno para interceptar el SDK y CLI de AWS hacia Floci
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1
export AWS_ENDPOINT=http://localhost:4566

# Alias para facilitar los comandos manuales
alias aws-local="aws --endpoint-url=$AWS_ENDPOINT"

echo "✅ [Floci] Variables de entorno cargadas y alias 'aws-local' activado."