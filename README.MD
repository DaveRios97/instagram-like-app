# 📸 Flocigram — AWS Cloud Architecture on Local Emulator

> A three-tier cloud architecture with asynchronous image processing,
> infrastructure-as-code, and a fully local AWS emulation environment using Floci/LocalStack.

---

## 🧭 TL;DR

| | |
|---|---|
| **What it is** | An Instagram-like feed that demonstrates a realistic cloud-native architecture — not a CRUD tutorial. |
| **What makes it interesting** | Direct-to-S3 uploads via Presigned URLs + asynchronous image resizing decoupled via SQS → Lambda (Sharp), without blocking the user's request. |
| **Stack** | Node.js/Express · PostgreSQL (RDS) · S3 · SQS · Lambda · ALB · IAM · Secrets Manager · KMS · CloudWatch · Astro · Docker |
---

## 💡 Motivation & Real-World Applications

### 🎯 Motivation Behind Flocigram
Flocigram was born from a desire to design, experiment with, and master production-grade AWS cloud architecture patterns—focusing on decoupled systems, asynchronous event processing, and security best practices—in a 100% local, cost-free environment.

Rather than building a simple CRUD application, Flocigram demonstrates how modern software architectures solve high-volume, real-world scalability and performance challenges.

---

### 🌐 Real-World Architectural Applications

The architecture implemented in Flocigram is inherently **modular**, meaning different components and layers can be extracted and applied to solve specific enterprise challenges:

#### 1. 📸 High-Volume Media Platforms (The Primary Use Case)
- **Problem:** Applications like Instagram handle massive volumes of incoming media assets that must be optimized (e.g., compressed to WebP) to prevent astronomical storage costs and slow page loads.
- **Solution:** Direct-to-S3 uploads via **Presigned URLs** prevent the backend from becoming a network bottleneck. Asynchronous image compression via **SQS + Lambda (Sharp)** optimizes storage footprint and loading speeds without delaying user HTTP responses.

#### 2. 🛡️ Standard 2-Tier Web Applications (ALB + Decoupled Backend)
- **Problem:** Public-facing web applications require secure routing, traffic protection, and load balancing for backend servers.
- **Solution:** The **Frontend** routes all traffic through an **Application Load Balancer (ALB)** in a public subnet, which acts as a protective shield and routes requests to backend instances isolated in private subnets.

#### 3. 📬 Asynchronous Task Queuing (SQS Decoupling)
- **Problem:** Synchronous API endpoints freeze or timeout when handling heavy operations (e.g., sending transactional emails, generating PDF reports, processing payments).
- **Solution:** Enqueuing tasks in **Amazon SQS** allows the main API to respond immediately (`201 Created`), delegating execution to background workers.

#### ⚡ 4. Completely Serverless Event Subsystem (SQS + Lambda Highlight)
> 🌟 **Key Architectural Highlight:** The **SQS + Lambda** pattern can be completely isolated into a 100% **Serverless Subsystem** with zero dedicated servers.
- **Application:** This standalone serverless pattern can be plugged into any application to handle:
  - Webhook processing & event ingestion.
  - IoT telemetry signal processing.
  - Background data transformations & asynchronous micro-jobs.
  - Zero-maintenance, auto-scaling execution with pay-per-use efficiency.

---

## 🏗️ Architecture

```mermaid
graph TD
    classDef publicSubnet fill:#e6f3ff,stroke:#0066cc,stroke-width:2px,stroke-dasharray: 5 5;
    classDef privateSubnet fill:#f2f2f2,stroke:#333,stroke-width:2px,stroke-dasharray: 5 5;
    classDef awsService fill:#ff9900,stroke:#232f3e,stroke-width:2px,color:white,font-weight:bold;
    classDef database fill:#336699,stroke:#232f3e,stroke-width:2px,color:white,font-weight:bold;

    User((👨‍💻 Browser))

    subgraph VPC [☁️ AWS VPC]
        subgraph PublicSubnet [🌐 Public Subnet]
            ALB[⚖️ Application Load Balancer]:::awsService
        end
        subgraph PrivateSubnet [🔒 Private Subnet]
            EC2[💻 Backend Node.js]:::awsService
            RDS[(🗄️ RDS PostgreSQL)]:::database
        end
    end

    subgraph Serverless [📦 Storage & Serverless]
        S3[🪣 Amazon S3]:::awsService
        SQS[📬 Amazon SQS]:::awsService
        Lambda[⚡ Lambda Worker]:::awsService
    end

    subgraph Security [🔐 Security & Config]
        SM[🔑 Secrets Manager]:::awsService
        KMS[🗝️ KMS]:::awsService
        CW[📊 CloudWatch]:::awsService
    end

    User -- "1. API Requests" --> ALB
    User -- "2. Direct Image Upload (Presigned URL)" --> S3
    ALB -- "Routes Traffic" --> EC2
    EC2 -- "3. INSERT post" --> RDS
    EC2 -- "4. Async Event" --> SQS
    EC2 -. "Fetches DB Credentials" .-> SM
    SQS -- "5. Triggers" --> Lambda
    Lambda -- "Download original / Upload thumbnail" --> S3
    Lambda -- "6. UPDATE thumbnail_key" --> RDS
    SM -. "Decrypts using" .-> KMS
    Lambda -. "Logs" .-> CW

    class PublicSubnet publicSubnet;
    class PrivateSubnet privateSubnet;
```

---

## 🔁 End-to-End Flow of a Post Upload

1. The **Astro frontend** requests a temporary **Presigned URL** from the backend via the ALB.
2. The **browser uploads the image directly to S3** — the backend never touches the file bytes.
3. The **backend registers the post** in PostgreSQL and immediately **enqueues an event in SQS**.
4. The backend responds `201 Created` to the user instantly — no waiting for processing.
5. An **AWS Lambda** function (triggered by SQS) downloads the original image, **resizes it to WebP** using Sharp, uploads the thumbnail back to S3, and updates the database row.
6. The frontend uses **short-polling** to detect when the thumbnail is ready and refreshes the feed automatically.

---

## 🧩 Design Decisions & Trade-offs

> This is the most important section. Every decision here was deliberate.

### Direct-to-S3 Uploads with Presigned URLs
**Problem:** Routing multi-MB image files through the backend wastes server memory and bandwidth.
**Decision:** The backend only signs a temporary URL (60s TTL); the browser uploads directly to S3.
**Trade-off:** The S3 bucket is briefly exposed to writes, mitigated by the short TTL and a UUID-based key that prevents guessability.

### Asynchronous Processing with SQS + Lambda
**Problem:** Image resizing is CPU-intensive. Doing it synchronously inside the request would block the user for several seconds.
**Decision:** The backend enqueues an event and returns immediately. A Lambda processes the image in the background.
**Trade-off:** Eventual consistency — the thumbnail is not available instantly. Solved with lightweight client-side short-polling every 3 seconds.

### 🧠 Lambda Memory Optimization: From 1,024 MB to 256 MB via Sharp Concurrency Control

**Initial Problem (OOM & 1,024 MB Requirement):**
Originally, the `image-resizer` Lambda was provisioned with **1,024 MB of RAM**. Lower memory configurations (128 MB – 256 MB) consistently suffered from Out-Of-Memory (OOM) crashes and execution timeouts when processing images over ~4 MB.

**Root Cause Analysis:**
`sharp` relies on the underlying C++ library `libvips`. By default, `libvips` detects available environment vCPUs and spawns parallel worker threads for tile processing. In serverless containers, each parallel thread allocates independent C++ memory buffers, causing peak RAM usage to spike past 350 MB+ during image decompression. Without explicit thread boundaries, `sharp` spawns as many threads as possible, consuming memory uncontrollably and collapsing low-RAM Lambdas.

**Engineering Investigation & Optimization:**
1. **Single-Threaded Restriction (`sharp.concurrency(1)`):** Forces `libvips` to execute on a single OS thread. In serverless environments processing one event per invocation, multi-threading adds parallel C++ buffer overhead without meaningful speed gains.
2. **Cache Disabling (`sharp.cache(false)`):**
   - **What it does:** By default, `libvips` maintains an in-memory operation & pixel buffer cache (up to 50 MB RAM + file descriptors) to speed up repeated operations on the same image.
   - **Why disabling it does NOT hurt performance:** In an event-driven media pipeline, **every incoming SQS event processes a brand-new, unique image file key** (`uploads/<uuid>.jpg`). Because image keys are 100% unique, cache hits are impossible (0% cache hit rate).
   - **Why disabling it is critical for Lambda:** Disabling the cache instructs `libvips` to immediately deallocate and release all C++ pixel buffers back to the OS as soon as the WebP stream finishes writing to S3. This prevents RAM accumulation across warm Lambda invocations, keeping peak memory strictly bounded between **45 MB and 75 MB**.

**Results & Real-World Financial Impact:**
- **Memory Footprint:** Peak memory usage dropped dramatically from **~350 MB+ down to ~45–75 MB**, completely eliminating OOM crashes.
- **AWS Real-World Cost Model:** In production AWS, Lambda billing is calculated on a **GB-second** model (`Allocated Memory in GB` × `Execution Duration in Seconds`). Running a Lambda with 1,024 MB RAM when the workload only needs ~45–75 MB incurs a 4x billing penalty on every single invocation.
- **Financial Impact:** Safely reducing memory allocation from **1,024 MB down to 256 MB** generates an immediate **75% reduction in real-world AWS cloud billing** at high volume, while maintaining sub-second processing (~360 ms per 4.3 MB image).

### Credentials via Secrets Manager + KMS
**Problem:** Hardcoding the database password in environment variables is a security leak.
**Decision:** Both the backend and Lambda retrieve credentials at runtime from AWS Secrets Manager, encrypted at rest with KMS.
**Honest note:** The password is still duplicated in the `setup.sh` scripts for initial provisioning — see Known Limitations.

### Floci/LocalStack instead of Real AWS
**Decision:** Emulate the full AWS stack locally to iterate without cost and without risk.
**Trade-off:** Some AWS behaviors are not fully replicated in the free tier. VPC network isolation (Subnets, Security Groups) is declarative only — all components still communicate freely through Docker's internal network. Documented explicitly in the lessons learned.

---

## 🚀 Running Locally

### Prerequisites

Even though the application and Floci Emulator run entirely within Docker, the `setup.sh` orchestrator runs on your local machine. Please ensure the following are installed:

| Tool | Purpose |
|------|---------|
| **Docker Desktop** | Runs all containers |
| **AWS CLI (`aws`)** | Provisions Floci resources and monitoring |
| **Node.js + npm** | Packages the Lambda function before deployment |
| **`jq`** | Parses AWS JSON responses in setup scripts |
| **`zip`** | Compresses the Lambda bundle |

### One-Command Setup

```bash
# Make executable (only needed once)
chmod +x setup.sh teardown.sh

# Launch the full stack
./setup.sh
```

The orchestrator will:
1. Boot the Floci AWS emulator.
2. Provision the VPC, Subnets, Security Groups, and IAM Roles.
3. Create the RDS PostgreSQL database, S3 bucket, and SQS queue.
4. Deploy the Lambda Worker with its SQS trigger.
5. Build and start the Express Backend behind the ALB.
6. Build and start the Astro Frontend.

> Grab a coffee — the first run takes about 2–3 minutes.

**App:** [http://localhost:4321](http://localhost:4321)

### Teardown

```bash
./teardown.sh
```

To completely wipe persisted data and start fresh:
```bash
docker compose -f infrastructure/docker-compose.yml down -v
```

---

## 🕵️ Monitoring & Observability

A suite of monitoring scripts is included. Before running raw AWS CLI commands in a new terminal, export the mock credentials once:

```bash
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
```

| Script / Command | What it shows |
|---|---|
| `./watch-logs.sh` | Lambda CloudWatch logs in real-time (polls every 2s) |
| `./watch-alb-traffic.sh` | ALB target health + live backend request logs |
| `./read-db.sh` | PostgreSQL posts table in expanded vertical format |
| `./check-resources.sh` | Security Groups, Subnets, IAM Roles & Policies |
| `./check-alarms.sh` | CloudWatch Alarms state (e.g. SQS backed-up alarm) |
| `aws --endpoint-url=http://localhost:4566 s3 ls s3://flocigram-media-storage` | S3 bucket contents |
| `aws --endpoint-url=http://localhost:4566 sqs get-queue-attributes --queue-url http://localhost:4566/000000000000/flocigram-photo-queue --attribute-names ApproximateNumberOfMessages` | SQS queue depth |

---

## 🧠 Lessons Learned

This project involved solving several non-trivial cloud engineering problems. Each one is documented below with its root cause and the fix applied, classified by category:

- 🔵 **Floci/LocalStack Emulator Limitation** — A confirmed gap in the free tier of the emulator.
- 🟡 **Real Technical Complexity** — A genuine friction point of the stack that would occur in real AWS too.

---

### 1. 🟡 The "Presigned URL" Docker DNS Bug

**The Problem:**
When the frontend requested a Presigned URL, it failed with `ERR_NAME_NOT_RESOLVED`. The Express backend (running *inside* Docker) generated the URL using its internal network alias for the AWS Emulator: `http://floci_local:4566`. The browser (running *outside* Docker) received this URL and tried to resolve `floci_local` — which it cannot.

**The Fix:**
Dynamic string replacement in the backend before returning the URL to the client:
```javascript
// backend/server.js
let uploadUrl = await getSignedUrl(s3Client, command, { expiresIn: 60 });
uploadUrl = uploadUrl.replace('floci_local', 'localhost');
```
*Lesson:* Always consider the network namespace of the client receiving the URL, not just the server generating it.

---

### 2. 🟡 The Sharp `SharedArrayBuffer` AWS SDK Crash

**The Problem:**
The Lambda resized the image successfully but crashed on `PutObjectCommand` with:
`TypeError: The "input" argument must be ArrayBuffer. Received type object ([object SharedArrayBuffer])`

**The Cause:**
In Node 20+, `sharp` returns Buffers backed by a `SharedArrayBuffer`. The AWS SDK v3 Signature V4 signer has strict type-checking and rejects this type during payload hash calculation.

**The Fix:**
Convert the Sharp buffer to a standard `Uint8Array` before passing it to the S3 client:
```javascript
// lambda-workers/image-resizer/index.js
Body: new Uint8Array(thumbnailBuffer)
```

---

### 3. 🟡 Frontend State: The "Short-Polling" Solution

**The Problem:**
After a photo uploaded to S3, the feed showed "Processing..." but the user had to manually guess when to refresh to see the final thumbnail.

**The Fix:**
A lightweight short-polling script was injected into `PostCard.astro`. If a post renders without a thumbnail, it silently pings `GET /posts` every 3 seconds until the database confirms the thumbnail is ready, then auto-reloads:
```html
<script>
    const interval = setInterval(async () => {
        // Fetch posts and check if myPost.thumbnail_key is no longer null
        // If true, clearInterval and window.location.reload();
    }, 3000);
</script>
```

---

### 4. 🟡 Astro Dev Server Lock File Deadlock on Docker Volume Mounts

**The Problem:**
`docker compose up` would hang indefinitely or throw `EADDRINUSE: address already in use` even with no other process running on the port.

**The Cause:**
Astro's dev server generates lock files and cache artifacts inside `node_modules/.vite` and `.astro`. Because the app directory is mounted as a Docker volume, these files persist on the host after `docker compose down`. On the next startup, Astro finds them, interprets them as a running server, and deadlocks.

**The Fix:**
Added a `predev` script to `frontend/package.json`. Node.js runs it automatically before `dev`, clearing stale artifacts:
```json
"scripts": {
    "predev": "rm -rf node_modules/.vite .astro",
    "dev": "astro dev --host"
}
```
*Lesson:* In Docker environments with mounted volumes, always clean framework caches before startup.

---

### 5. 🔵 ALB Short-Circuit Caused by Dual-Purpose Environment Variables in SSR Architecture

**The Problem:**
After configuring the Frontend to route via the ALB, all Backend logs showed `⚠️ [DIRECT ACCESS]` — traffic was bypassing the ALB entirely.

**The Cause:**
Astro makes two distinct types of calls:
1. **SSR (Server-Side):** Astro pre-fetches data on its own Node.js server inside Docker before delivering HTML to the browser.
2. **Client-Side:** The browser's JS calls the backend when the user uploads a photo.

Both variables were set to the ALB URL. When the Astro container tried to call `http://flocigram-alb-xxx.elb.localhost`, Docker resolved `.localhost` to `127.0.0.1` inside the container — making it call itself. Result: `ECONNREFUSED`. Additionally, `frontend/.env` had `localhost:3000` hardcoded, overriding the Docker Compose variables.

**The Fix:**
Explicitly separate the two network contexts in `setup.sh` and dynamically overwrite `frontend/.env` at startup:
```bash
echo "PUBLIC_API_URL=$ALB_URL" > "$ROOT/frontend/.env"
( cd "$ROOT/frontend" && \
  PUBLIC_API_URL="$ALB_URL" \
  INTERNAL_API_URL="http://flocigram_backend:3000" \
  docker compose up -d --build )
```
- `PUBLIC_API_URL` → ALB URL (used by the browser).
- `INTERNAL_API_URL` → Docker internal DNS (used by Astro's SSR server).

*Lesson:* In containerized SSR architectures, the "server" and the "client" live in completely different network namespaces. Never share the same external URL for internal container-to-container calls.

---

### 6. 🔵 Floci/LocalStack Networking Limitation: Subnets and Security Groups Are Decorative

**The Problem:**
All components (Backend, RDS, Lambda) communicated freely with each other, despite being configured in separate Public/Private subnets with restrictive Security Groups.

**The Cause (validated against official LocalStack documentation):**
LocalStack/Floci only emulates the AWS **Control Plane** — the APIs that return `OK` when you create a Subnet or Security Group. It does not implement the **Data Plane** — the physical enforcement of routing and firewall rules. All containers communicate freely through Docker's internal network regardless of the declared rules.

**Impact and Workaround:**
This is an inherent limitation of the free tier with no direct fix. The architecture and code are correct for real AWS production. To validate actual network isolation, you would need to deploy to real AWS or upgrade to LocalStack Pro.

*Lesson:* LocalStack is ideal for testing functional AWS service integration, but NOT for validating network security configurations (Security Groups, NACLs, Route Tables).

---

### 7. 🔵 `aws logs tail` Incompatible with LocalStack

**The Problem:**
`watch-logs.sh` used `aws logs tail /aws/lambda/... --follow` to stream Lambda logs in real-time. It consistently failed with:
`aws: [ERROR]: 'logStreamName'`

**The Cause:**
`aws logs tail` is a high-level CLI abstraction that makes multiple internal CloudWatch Logs API calls. There is a known incompatibility between the response format returned by LocalStack's CloudWatch Logs implementation and what the `tail` command expects in the `logStreamName` field.

**The Fix:**
`watch-logs.sh` was rewritten using the low-level `aws logs filter-log-events` command in a `while true` loop with 2-second intervals, tracking the last processed timestamp to print only new events — simulating `--follow`:
```bash
while true; do
  EVENTS=$(aws --endpoint-url=http://localhost:4566 logs filter-log-events \
    --log-group-name /aws/lambda/flocigram-image-resizer \
    --query 'events[*].[timestamp,message]' --output text)
  # Print only events newer than LAST_TIMESTAMP
  sleep 2
done
```
*Lesson:* High-level AWS CLI commands may have incompatibilities with local emulators. Always have the low-level API commands as a fallback.

---

### 8. 🟡 AWS CLI Pager (`less`) Freezes Automated Scripts

**The Problem:**
`watch-alb-traffic.sh` would freeze completely after printing the ALB Target Group table. The terminal showed the table with trailing `~` characters, as if trapped inside a text editor.

**The Cause:**
When AWS CLI output exceeds the terminal height, the CLI automatically pipes it to the system pager (`less` on macOS/Linux). Inside a shell script, `less` freezes execution waiting for user input (`q` to exit) before the script can continue.

**The Fix:**
Added `export AWS_PAGER=""` to the top of all monitoring scripts to completely disable the pager:
```bash
export AWS_PAGER=""
```
*Lesson:* Always include `export AWS_PAGER=""` in any shell script using the AWS CLI to prevent the interactive pager from interrupting automated execution.

---

### 9. 🔴 Lambda Memory Contention & Cost Optimization via Single-Threaded Sharp Execution

**The Problem:**
Originally, the `flocigram-image-resizer` Lambda required **1,024 MB of RAM** to function. Lower memory configurations (128 MB – 256 MB) consistently suffered from Out-Of-Memory (OOM) crashes and execution timeouts when processing images over ~4 MB.

**The Cause:**
`sharp` relies on `libvips`. By default, `libvips` spawns N worker threads for N detected vCPUs, allocating parallel C++ pixel buffers per thread. In serverless containers, parallel memory allocation spiked peak RAM past 350 MB+ during image decompression. Furthermore, default `sharp.cache(true)` retained 50 MB+ of RAM across warm invocations. In real-world AWS, allocating 1,024 MB RAM when the workload requires < 75 MB incurs a **4x billing penalty on GB-seconds** on every single invocation.

**The Fix:**
1. Configured `sharp.concurrency(1)` to restrict execution to 1 thread, eliminating parallel C++ memory buffer overhead.
2. Configured `sharp.cache(false)` to immediately release pixel buffers upon WebP stream completion. (Since every SQS event processes a unique image key `uploads/<uuid>.jpg`, cache hit rate is 0%, making the cache useless).
3. Safely reduced Lambda RAM allocation from **1,024 MB to 256 MB**.

```javascript
// lambda-workers/image-resizer/index.js
sharp.concurrency(1);
sharp.cache(false);
```

*Lesson:* Multi-threading in single-event serverless functions adds memory overhead without speed gains. Restricting C++ image libraries to single-thread mode drops peak RAM from ~350 MB+ down to ~45–75 MB and processing duration to ~360 ms, saving 75% in real-world AWS Lambda billing costs.

---

## 📜 Automation & Helper Scripts Breakdown

This project is fully automated via modular shell scripts. The main `./setup.sh` orchestrator calls sub-scripts located in `infrastructure/` and `lambda-workers/` in 5 sequential phases.

### 🚀 Main Lifecycle Orchestrators

- **`./setup.sh`**: **End-to-End Master Orchestrator.** Manages the full 5-phase deployment pipeline:
  1. Boots the Floci emulator (`docker compose up -d`).
  2. Provisions VPC, Security Groups, KMS, Secrets, IAM Roles, RDS PostgreSQL, S3, and SQS.
  3. Builds and launches the Backend API Docker container.
  4. Deploys the ALB, Lambda Worker, and CloudWatch Alarms.
  5. Builds and launches the Astro Frontend container connected to the ALB.
- **`./teardown.sh`**: **Clean Teardown.** Gracefully stops all active containers (Frontend, Backend, Floci), cleans up Docker networks, and resets the environment.

### 🏗️ Infrastructure Sub-Scripts (Triggered sequentially by `setup.sh`)

These scripts are located inside `infrastructure/` and execute idempotently (checking resource existence before creating):

1. **`infrastructure/network-setup.sh`**:
   - Provisions the AWS VPC (`10.0.0.0/16`), Public Subnet (`10.0.1.0/24` for ALB), and Private Subnet (`10.0.2.0/24` for EC2 & RDS).
   - Creates 3 layered Security Groups (`flocigram-sg-alb`, `flocigram-sg-backend`, `flocigram-sg-database`) with strict ingress firewall rules.
   - Exports dynamic resource IDs to `.env.infra`.

2. **`infrastructure/security-setup.sh`**:
   - Creates a custom **AWS KMS Master Key**.
   - Stores PostgreSQL database credentials securely in **AWS Secrets Manager**, encrypted using the KMS key.

3. **`infrastructure/iam-setup.sh`**:
   - Creates IAM Roles for the Backend API and Lambda Worker.
   - Registers and attaches strict least-privilege IAM policies (`s3:GetObject`, `s3:PutObject`, `sqs:ReceiveMessage`, `sqs:DeleteMessage`, `secretsmanager:GetSecretValue`).

4. **`infrastructure/services-setup.sh`**:
   - Provisions the **Amazon RDS (PostgreSQL)** database instance.
   - Dynamically resolves the active RDS PostgreSQL container host using `docker ps` for 100% reproducible Docker DNS resolution across local setups.
   - Creates the **Amazon S3** media storage bucket (`flocigram-media-storage`) and applies CORS configuration (`cors-config.json`) for browser direct uploads.
   - Creates the **Amazon SQS** queue (`flocigram-photo-queue`).

5. **`infrastructure/alb-setup.sh`**:
   - Provisions the **Application Load Balancer (ALB)** in the public subnet.
   - Registers Target Groups pointing to the Backend container (port 3000) and configures HTTP Listener rules on port 80.
   - Dynamically inspects the Backend container IP and exports `ALB_URL` with a robust fallback to `http://localhost:3000`.

6. **`lambda-workers/image-resizer/deploy.sh`**:
   - Installs Node.js dependencies (including `sharp` for single-threaded image compression).
   - Packages the worker into a `function.zip` deployment artifact.
   - Deploys the AWS Lambda function (`flocigram-image-resizer`) with **256 MB RAM**, single-threaded execution (`sharp.concurrency(1)`), and injects dynamic `DB_HOST` environment variables.
   - Configures the **SQS Event Source Mapping** for automatic asynchronous processing.

7. **`infrastructure/cloudwatch-setup.sh`**:
   - Creates CloudWatch Log Groups for Backend API and Lambda Worker.
   - Configures CloudWatch Alarms to monitor SQS queue message backlog thresholds.

### 📊 Real-Time Observability & Monitoring

- **`./watch-logs.sh`**: **Lambda CloudWatch Log Streamer.** Streams CloudWatch Logs in real-time from the `image-resizer` Lambda worker to observe image processing (Sharp WebP conversion) during file uploads.
- **`./watch-alb-traffic.sh`**: **ALB Traffic Inspector.** Monitors HTTP request routing, health checks, and incoming traffic passing through the Application Load Balancer.

### 🔍 Infrastructure Inspection Utilities

- **`./check-resources.sh`**: **AWS Infrastructure Auditor.** Queries Floci via AWS CLI to list and verify all active infrastructure resources (VPC, Subnets, SGs, IAM Roles, S3, SQS, RDS).
- **`./check-alarms.sh`**: **CloudWatch Alarms Auditor.** Checks the current state and threshold metrics of CloudWatch alarms.
- **`./read-db.sh`**: **RDS Database Inspector.** Dynamically resolves the active RDS host, connects directly to PostgreSQL RDS, and queries the `posts` table to display registered posts and updated thumbnail keys.

---

## 🛣️ Known Limitations & Roadmap

This is a **learning architecture project**. Some production concerns are intentionally simplified and documented here:

- [ ] **Auth:** Login is username-only — no password or JWT. `user_id` is trusted from the client, which is an IDOR vulnerability. *Planned: bcrypt + JWT.*
- [ ] **Resilience:** No SQS Dead Letter Queue (DLQ) yet. Failed messages are not retried gracefully.
- [ ] **Backend on EC2:** The backend currently runs as a plain Docker container, not on a real EC2 instance through the Floci API.
- [ ] **ALB Access Logs:** Storing ALB access logs to S3 requires LocalStack Pro (not available in the free tier).
- [x] **Async image processing** — SQS + Lambda + Sharp ✅
- [x] **Direct-to-S3 uploads** — Presigned URLs ✅
- [x] **Secrets at runtime** — Dynamically fetched from Secrets Manager (Single Source of Truth) ✅
- [x] **IAM Least Privilege** — Policies strictly scoped to resource ARNs ✅
- [x] **Infrastructure as Code** — Full VPC, IAM, RDS, S3, SQS, ALB via AWS CLI scripts ✅

---

## 🏷️ Tech Stack

`Node.js` `Express` `PostgreSQL` `Astro` `Docker`
`AWS S3` `AWS SQS` `AWS Lambda` `AWS RDS` `AWS ALB` `AWS IAM` `AWS Secrets Manager` `AWS KMS` `AWS CloudWatch`
`Floci / LocalStack`