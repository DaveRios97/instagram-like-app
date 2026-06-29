# Blueprint de Arquitectura: Applicacion similar a Instagram en AWS Local (Flocigram)

Este documento contiene la especificación técnica avanzada y el plan de ejecución paso a paso para construir una aplicacion similar a Instagram aislado, seguro y desacoplado utilizando el emulador local **Floci**, enfocado en un flujo de aprendizaje 100% manual mediante comandos de AWS CLI automatizados de forma eficiente e idempotente.

## 1. Especificación Técnica de la Arquitectura

El diseño implementa una **Arquitectura de Tres Capas (Three-Tier Architecture)** adaptada para un entorno de emulación local estricto. Toda la infraestructura se construye mediante comandos nativos de AWS, garantizando la paridad absoluta con un despliegue real en producción.

### Componentes de la Infraestructura
* **Capa de Enrutamiento (Subred Pública):** Un *Application Load Balancer (ALB)* que actúa como el punto de entrada lógico. Recibe el tráfico del cliente, maneja las cabeceras de comunicación y distribuye las peticiones hacia la capa de aplicación.
* **Capa de Aplicación (Subred Privada):** Un contenedor dedicado en la red de Docker que simula la instancia *Amazon EC2* ejecutando la API backend en Node.js.
* **Capa de Datos (Subred Privada):** Una base de datos *Amazon RDS (PostgreSQL)* administrada y desplegada dinámicamente por Floci a través del socket de Docker, configurada lógicamente para aceptar conexiones del backend.
* **Capa de Almacenamiento y Eventos (Global/Desacoplada):**
  * *Amazon S3:* Bucket nativo para almacenar imágenes originales y miniaturas optimizadas, configurado con políticas de acceso compartido.
  * *Amazon SQS:* Cola de mensajería estándar para recibir eventos de carga multimedia, desacoplando el backend de procesos pesados de CPU.
  * *AWS Lambda:* Función serverless nativa en Floci que procesa los mensajes de SQS de forma asíncrona. Utiliza la librería de alto rendimiento **Sharp** para procesar, redimensionar y optimizar las imágenes.

---

## 2. Pre-requisitos y Configuración Local

### 2.1 Entorno de Contenedores (Docker)

Para garantizar una experiencia pura de AWS, el archivo `docker-compose.yml` contiene **únicamente a Floci**. Al darle acceso al socket de Docker, Floci se encargará de inicializar de forma transparente las bases de datos (RDS) y los entornos de ejecución (Lambda) cuando se le ordene por comando.

```yaml
# infrastructure/docker-compose.yml
version: '3.8'

services:
  floci:
    image: floci/floci:latest
    container_name: floci_local
    ports:
      - "4566:4566"  # Puerto único para todos los servicios de AWS emulados
    environment:
      - AWS_ACCESS_KEY_ID=test
      - AWS_SECRET_ACCESS_KEY=test
      - AWS_DEFAULT_REGION=us-east-1
      - FLOCI_HOST=localhost
      - DEBUG=1           # Activa logs detallados para ver errores de API y sintaxis
      - PERSIST_STATE=1   # Guarda el estado de tus subnets, RDS, SQS, etc.
      - S3_PERSIST=1      # Fuerza a S3 a escribir los archivos en el volumen
    volumes:
      - floci_data:/var/lib/floci
      - /var/run/docker.sock:/var/run/docker.sock  # Permite a Floci levantar tus RDS y Lambdas

volumes:
  floci_data:
```

### 2.2 Configuración de Variables del Entorno

Configura tu terminal local para interceptar los comandos tradicionales de AWS y redirigirlos al entorno de Floci:

```bash
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1
export AWS_ENDPOINT=http://localhost:4566

# Alias útil para no escribir el endpoint en cada comando
alias aws-local="aws --endpoint-url=$AWS_ENDPOINT"
```

---

## 3. Desglose del Plan de Desarrollo Paso a Paso

### 🔹 Fase 0: Configuración del Entorno Local
1. **Levantar el emulador:** Ejecutar `docker compose up -d` dentro de la carpeta `infrastructure/`.
2. **Verificar conectividad:** Ejecutar `aws-local ec2 describe-instances` para confirmar que la API de Floci responde con un JSON estructurado.

### 🔹 Fase 1: Red Lógica, Seguridad e Identidades (VPC & IAM)
1. **Aprovisionamiento de Red Lógica Dinámica e Idempotente:** * Validar si la VPC ya existe para evitar duplicados. Si no existe, crear la VPC (`10.0.0.0/16`).
   * Capturar el `VpcId` devuelto dinámicamente usando `jq` y exportarlo a un archivo temporal de entorno (`.env.infra`).
   * Utilizando el ID almacenado, crear tres subredes: pública (`10.0.1.0/24` para el ALB), privada (`10.0.2.0/24` para el Backend) y otra privada de datos (`10.0.3.0/24` para el RDS), guardando secuencialmente sus `SubnetId`.
2. **Capa de Seguridad de Datos:** Generar una llave de encriptación en **AWS KMS** y almacenar las credenciales maestras de la base de datos dentro de **Secrets Manager**, encriptadas con dicha llave.
3. **Principio de Menor Privilegio (IAM):**
   * Diseñar y registrar las políticas JSON correspondientes para el rol de tu backend (`ec2-policy.json`).
   * Diseñar la política para la Lambda (`lambda-policy.json`), asegurando permisos explícitos para el consumo y borrado de mensajes en SQS (`sqs:ReceiveMessage`, `sqs:DeleteMessage`), así como la descarga y subida de objetos en S3 (`s3:GetObject`, `s3:PutObject`).
4. **Security Groups (Firewalls Lógicos):**
   * `flocigram-sg-alb`: Permitir tráfico entrante en puerto 80.
   * `flocigram-sg-backend`: Permitir tráfico solo si proviene del `flocigram-sg-alb`.
   * `flocigram-sg-database`: Permitir tráfico en puerto 5432 solo si proviene del `flocigram-sg-backend`.

### 🔹 Fase 2: Capa de Persistencia y Mensajería (RDS, S3 & SQS)
1. **Persistencia de Datos (RDS Puro):** Crear un grupo de subredes de base de datos con tus subredes privadas e instanciar la base de datos usando `aws rds create-db-instance`. *Verificar en la terminal que Floci levante automáticamente el contenedor de Postgres mapeado de forma interna.*
2. **Almacenamiento de Archivos y Control de Acceso (S3 & CORS):** * Crear el bucket de **Amazon S3** (`flocigram-media-storage`).
   * Aplicar un archivo de configuración de CORS (`cors-config.json`) al bucket mediante el CLI para permitir que el frontend local (ej. `http://localhost:5173`) consuma o suba recursos directamente sin bloqueos del navegador.
3. **Sistema de Colas:** Crear la cola estándar en **Amazon SQS** (`flocigram-photo-queue`) que recibirá las tareas de redimensionamiento.

### 🔹 Fase 3: Lógica de Cómputo y Balanceo (EC2, Lambda & ALB)
1. **El Trabajador Asíncrono (Lambda con Sharp):** * Desarrollar el script de Node.js encargado de escuchar los eventos de SQS. El paquete debe incluir la librería **Sharp** para la manipulación de imágenes.
   * Empaquetarlo en un `.zip` y desplegarlo en Floci usando `aws lambda create-function`, asociándole el rol de IAM creado en la Fase 1.
   * Configurar el *Event Source Mapping* para enlazar la cola SQS con la Lambda, activando el procesamiento automático.
2. **Configuración del Servidor Principal (Simulación EC2):** Crear un Dockerfile para el código de backend. Ejecutarlo en su propio contenedor dentro de la misma red de Docker que Floci. Su lógica debe conectarse a las APIs de Floci para extraer las credenciales desde Secrets Manager antes de iniciar el servidor.
3. **Configuración del Balanceador y Reglas de Origen:** Crear el **ALB** asignándolo a las subredes públicas y enlazando su *Target Group* al puerto expuesto por el contenedor de backend. Asegurar que el backend configure las cabeceras CORS adecuadas en sus respuestas HTTP.

### 🔹 Fase 4: Integración del Cliente (Frontend Local)
1. **Inicialización del Cliente:** Configurar la aplicación frontend en tu máquina local.
2. **Mapeo de Variables:** Configurar el archivo `.env` del frontend apuntando al puerto del ALB local administrado por Floci.
3. **Validación Visual de S3:** Conectar un cliente S3 gráfico (como *Cyberduck*) a `http://localhost:4566` usando las credenciales `test` para ver en tiempo real cómo se suben las fotos originales y cómo la Lambda deposita las miniaturas optimizadas.

### 🔹 Fase 5: Telemetría (CloudWatch)
1. **Centralización de Logs:** Configurar el backend y la Lambda para redirigir sus salidas de logs hacia **Amazon CloudWatch Logs** en Floci.
2. **Monitoreo de Infraestructura:** Crear una alarma de CloudWatch que rastree la métrica de mensajes visibles en SQS para simular alertas de sobrecarga en el sistema de procesamiento.

---

## 4. Consideraciones Técnicas Adicionales

### 4.1 Configuración del Cliente AWS en el Código
Al interactuar con las APIs nativas de AWS expuestas en el puerto `4566`, tu código utiliza la configuración estándar del SDK apuntando al endpoint local.

```javascript
// Ejemplo de configuración limpia en Node.js (SDK v3)
import { S3Client } from "@aws-sdk/client-s3";

const s3Client = new S3Client({
  endpoint: process.env.AWS_ENDPOINT || "http://localhost:4566",
  region: "us-east-1",
  credentials: {
    accessKeyId: "test",
    secretAccessKey: "test"
  }
});
```

### 4.2 Limitaciones Tolerables del Entorno Local
| Servicio | Comportamiento en Floci | Acción Recomendada |
|----------|-------------------------|--------------------|
| **VPC / Subnets** | Registra los IDs lógicos para compatibilidad de comandos, pero no aísla el tráfico IP de tu máquina. | Pasar los IDs correctos capturados por los scripts para simular buenas prácticas de arquitectura. |
| **IAM / SGs** | Valida la sintaxis de las políticas y mapea los firewalls lógicos, pero no bloquea los accesos locales por defecto. | Escribir las políticas JSON con el principio de menor privilegio de todas formas para entrenar la lógica real de AWS. |

### 4.3 Automatización Dinámica e Idempotencia
Para evitar errores al ejecutar los scripts de infraestructura múltiples veces, se implementan consultas de validación previas (`describe-*`) combinadas con el procesador JSON `jq`.

```bash
# Ejemplo de script de red dinámico e idempotente (network-setup.sh)
EXISTING_VPC=$(aws-local ec2 describe-vpcs --filters "Name=cidr,Values=10.0.0.0/16" | jq -r '.Vpcs[0].VpcId // empty')

if [ -z "$EXISTING_VPC" ]; then
  echo "Creando nueva VPC..."
  VPC_ID=$(aws-local ec2 create-vpc --cidr-block 10.0.0.0/16 | jq -r '.Vpc.VpcId')
else
  echo "La VPC ya existe con ID: $EXISTING_VPC"
  VPC_ID=$EXISTING_VPC
fi

echo "VPC_ID=$VPC_ID" > .env.infra
```

### 4.4 Flujo Interno de Procesamiento de Imágenes (Sharp)
La Lambda no cuenta con almacenamiento persistente pesado, por lo que el procesamiento se realiza optimizando los flujos en memoria:
1. **Lectura del Evento:** La Lambda se dispara con un array de registros de SQS que contienen la información del objeto modificado en S3.
2. **Descarga Temporal:** Descarga el buffer de la imagen original desde el bucket `flocigram-media-storage`.
3. **Procesamiento de Píxeles (Sharp):** Utiliza la librería para redimensionar la imagen a dimensiones estándar de feed (ej. 1080x1080 píxeles, formato WebP con compresión al 80% para optimizar la transferencia de red).
4. **Almacenamiento Final:** Sube el buffer resultante de Sharp de vuelta a S3 bajo un prefijo estructurado (ej. `thumbnails/`).
5. **Confirmación:** Elimina el mensaje de la cola SQS al concluir con éxito.

---

## 5. Estructura del Repositorio Sugerida

```text
flocigram-clone-aws-local/
├── infrastructure/              # Configuración y Scripts de AWS en Floci
│   ├── docker-compose.yml       # Solo Floci + Docker Socket
│   ├── network-setup.sh         # SCRIPT MANUAL 1: VPC, Subnets, ALB, SGs + jq
│   ├── security-setup.sh        # SCRIPT MANUAL 2: KMS, Secrets, IAM
│   ├── services-setup.sh        # SCRIPT MANUAL 3: RDS, S3, SQS, Lambda + CORS
│   ├── cors-config.json         # Configuración de CORS para el Bucket S3
│   └── iam-policies/            # Estructuras de permisos JSON reales
│       ├── ec2-policy.json
│       └── lambda-policy.json   # Permisos específicos S3 y SQS
├── backend/                     # Código de la API REST (Tu EC2 simulada)
│   ├── src/
│   │   ├── config/              # Clientes del AWS SDK apuntando a http://localhost:4566
│   │   ├── controllers/
│   │   └── services/            # Lógica para interactuar con SQS, S3 y Secrets Manager
│   ├── Dockerfile               # Contenedor que emula la EC2 dentro de la red local
│   └── package.json
├── lambda-workers/              # Código serverless de procesamiento asíncrono
│   └── image-resizer/
│       ├── index.js             # Lógica de redimensionamiento usando Sharp
│       ├── package.json         # Dependencia de 'sharp' y '@aws-sdk/client-s3'
│       └── lambda.zip           # Archivo comprimido para desplegar en Floci
├── frontend/                    # Interfaz de usuario (React / Next.js)
│   └── src/
├── database/
│   └── schema.sql               # Inicialización de tablas de la base de datos
└── README.md                    # Guía principal del laboratorio
```

---

## 6. Checklist de Verificación Final

- [x] Contenedor central de Floci ejecutándose y con variables de persistencia activas.
- [x] Script `network-setup.sh` ejecutado de forma idempotente: VPC, subredes lógicas y Security Groups registrados guardando los IDs mediante `jq`.
- [x] Contraseña maestra guardada en Secrets Manager y encriptada mediante KMS.
- [x] Base de datos RDS PostgreSQL inicializada dinámicamente por Floci y con las tablas de `schema.sql`.
- [x] Bucket S3 con políticas de CORS configuradas mediante `cors-config.json` y cola SQS creados exitosamente vía AWS CLI.
- [x] Código de la Lambda empaquetado en `.zip` junto con la librería Sharp y cargado de forma nativa en Floci con su rol de ejecución correspondiente.
- [x] Contenedor del backend (EC2) iniciado en la misma red de Docker, extrayendo sus secretos de Floci.
- [ ] Frontend apuntando correctamente al endpoint lógico del ALB local sin bloqueos de origen cruzado (CORS).
- [ ] Verificación gráfica en Cyberduck de que las imágenes se procesan y almacenan en S3 dentro de las carpetas correspondientes.
- [ ] Flujo de logs visible en CloudWatch Logs local ante peticiones de la API.