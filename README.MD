# 📸 Quick Start - Commands Only

## ⚙️ Phase 0: Local Environment Initialization

```bash
# 1. Start the emulator
cd infrastructure/
docker compose up -d

# 2. Configure the environment (You only need chmod the very first time)
chmod +x setup-env.sh
source setup-env.sh

# 3. Verify connectivity
aws-local ec2 describe-vpcs
```

---

## 🛡️ Phase 1: Logical Network, Security & Identities (VPC & IAM)

```bash
# 1. Provision Network and Security Groups
chmod +x network-setup.sh
./network-setup.sh

# 2. Configure KMS Keys and Administrative Secrets
chmod +x security-setup.sh
./security-setup.sh

# 3. Configure IAM Roles and Policies
chmod +x iam-setup.sh
./iam-setup.sh
```

---

## 🗄️ Phase 2: Persistence & Messaging Layer (RDS, S3 & SQS)

```bash
# 1. Provision the Database, Storage, and Queue (also initializes DB Schema)
chmod +x services-setup.sh
./services-setup.sh
```

---

## ⚡ Phase 3: Compute & Serverless (Lambda & EC2 Backend)

```bash
# 1. Deploy the Serverless Image Resizer
cd ../lambda-workers/image-resizer/
chmod +x deploy.sh
./deploy.sh

# 2. Start the Express API (Simulating EC2 behind ALB)
cd ../../backend/
docker compose up -d

# 3. Configure the Application Load Balancer
cd ../infrastructure/
chmod +x alb-setup.sh
./alb-setup.sh
```

---

## 🎨 Phase 4: Frontend Interface

```bash
# 1. Start the Astro Development Server inside Docker
cd frontend/
docker compose up -d
# Open http://localhost:4321 in your browser!
```

---

## 📊 Phase 5: Observability & Monitoring (CloudWatch)

```bash
# 1. Provision CloudWatch Log Groups and Alarms
cd infrastructure/
chmod +x cloudwatch-setup.sh
./cloudwatch-setup.sh
```

---

## ✅ Verification & Testing

Once you have executed all the phases above, run these commands from the root directory to verify your infrastructure is working perfectly.

```bash
# 1. Load the generated environment variables
source infrastructure/.env.infra

# 2. ⚖️ Verify ALB (Should print the Load Balancer DNS)
echo -e "\n=== ALB URL ==="
aws --endpoint-url=http://localhost:4566 elbv2 describe-load-balancers --query 'LoadBalancers[0].DNSName' --output text

# 3. 🗄️ Verify Database & API (Should print a JSON with a new User ID)
echo -e "\n=== Creating Test User via Backend API ==="
curl -s -X POST http://localhost:3000/users -H "Content-Type: application/json" -d '{"username":"cloud_tester"}' | jq .

# 4. 📦 Verify S3 Bucket (Should list 'instagram-media-storage')
echo -e "\n=== S3 Buckets ==="
aws --endpoint-url=http://localhost:4566 s3 ls

# 5. ✉️ Verify SQS Queue (Should print 0 messages)
echo -e "\n=== SQS Queue Status ==="
aws --endpoint-url=http://localhost:4566 sqs get-queue-attributes --queue-url $SQS_QUEUE_URL --attribute-names ApproximateNumberOfMessages --query 'Attributes'

# 6. 📊 Verify CloudWatch Alarm (Should be OK or INSUFFICIENT_DATA)
echo -e "\n=== CloudWatch Alarm Status ==="
aws --endpoint-url=http://localhost:4566 cloudwatch describe-alarms --alarm-names sqs-photo-queue-backed-up --query 'MetricAlarms[0].StateValue' --output text
```

---

## 🗺️ Architecture Diagram (Final Design)

Below is the visual representation of our Cloud Infrastructure, showcasing the hybrid 2-subnet design and asynchronous SQS processing:

```mermaid
graph TD
    %% Define Styles
    classDef publicSubnet fill:#e6f3ff,stroke:#0066cc,stroke-width:2px,stroke-dasharray: 5 5;
    classDef privateSubnet fill:#f2f2f2,stroke:#333,stroke-width:2px,stroke-dasharray: 5 5;
    classDef awsService fill:#ff9900,stroke:#232f3e,stroke-width:2px,color:white,font-weight:bold;
    classDef database fill:#336699,stroke:#232f3e,stroke-width:2px,color:white,font-weight:bold;

    %% External
    User((👨‍💻 Frontend User))

    %% VPC
    subgraph VPC [☁️ AWS VPC]
        %% Public Subnet
        subgraph PublicSubnet [🌐 Public Subnet]
            ALB[⚖️ Application Load Balancer]:::awsService
        end

        %% Private Subnet
        subgraph PrivateSubnet [🔒 Private Subnet]
            EC2[💻 EC2 Backend Node.js]:::awsService
            RDS[(🗄️ RDS PostgreSQL)]:::database
        end
    end

    %% External AWS Services
    subgraph StorageAndAsync [📦 Storage & Serverless Processing]
        S3[🪣 Amazon S3 Bucket]:::awsService
        SQS[📬 Amazon SQS Queue]:::awsService
        Lambda[⚡ AWS Lambda Worker]:::awsService
    end

    subgraph SecurityConfig [🔐 Security & Config]
        SecretsManager[🔑 Secrets Manager]:::awsService
        KMS[🗝️ KMS]:::awsService
        CloudWatch[📊 CloudWatch]:::awsService
    end

    %% Connections
    User -- "HTTP API Requests" --> ALB
    User -- "Direct Image Upload (Presigned URL)" --> S3
    ALB -- "Routes Traffic" --> EC2
    
    EC2 -- "Queries (Security Group Isolated)" --> RDS
    EC2 -- "Generates Presigned URLs" --> S3
    EC2 -- "Sends Async Event" --> SQS
    EC2 -. "Fetches DB Credentials" .-> SecretsManager
    
    SQS -- "Triggers" --> Lambda
    Lambda -- "Downloads Heavy & Uploads Thumbnail" --> S3
    Lambda -- "Updates Thumbnail URL" --> RDS

    SecretsManager -. "Decrypts using" .-> KMS
    EC2 -. "Sends Logs" .-> CloudWatch
    ALB -. "Sends Logs" .-> CloudWatch

    %% Applying subnet styles
    class PublicSubnet publicSubnet;
    class PrivateSubnet privateSubnet;
```

---

## 🛑 Teardown / Cleanup

When you are done testing, you can cleanly shut down the entire infrastructure and backend to free up your computer's memory.

```bash
# 1. Stop the Frontend
cd frontend/
docker compose down

# 2. Stop the Backend API
cd backend/
docker compose down

# 3. Stop the Floci AWS Emulator
cd ../infrastructure/
docker compose down
```

*(Note: If you want to completely wipe all your databases and start fresh next time, you can run `docker compose down -v` inside the infrastructure folder to delete the persisted volumes).*

### 🚀 How to start it back up later:
When you want to work on the project again, simply run:
```bash
# 1. Start the Emulator
cd infrastructure/
docker compose up -d

# 2. Re-initialize the Database Tables & AWS Services
./services-setup.sh

# 3. Start the Backend API
cd ../backend/
docker compose up -d

# 4. Start the Frontend App
cd ../frontend/
docker compose up -d
```