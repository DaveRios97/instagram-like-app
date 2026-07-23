import { S3Client, GetObjectCommand, PutObjectCommand } from "@aws-sdk/client-s3";
import { SecretsManagerClient, GetSecretValueCommand } from "@aws-sdk/client-secrets-manager";
import pg from "pg";
import sharp from "sharp";

// Optimize Sharp for AWS Lambda: 1 thread to avoid thread contention & memory spikes
sharp.concurrency(1);
sharp.cache(false);

// Floci/LocalStack specific configuration for the SDK
const awsConfig = {
  // LocalStack injects LOCALSTACK_HOSTNAME into the Lambda container environment, but if missing fallback to floci_local
  endpoint: process.env.AWS_ENDPOINT || `http://${process.env.LOCALSTACK_HOSTNAME || 'floci_local'}:4566`,
  region: process.env.AWS_REGION || "us-east-1",
  credentials: {
    accessKeyId: process.env.AWS_ACCESS_KEY_ID || "test",
    secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY || "test"
  },
  forcePathStyle: true
};

const s3Client = new S3Client(awsConfig);
const secretsClient = new SecretsManagerClient(awsConfig);
const { Pool } = pg;

// Global variables for warm starts
let dbPool = null;

// Helper to initialize the DB pool outside the handler invocation to reuse it
async function getDbPool() {
  if (dbPool) return dbPool;

  console.log("🔒 Lambda: Fetching database credentials from Secrets Manager...");
  const command = new GetSecretValueCommand({ SecretId: "floci/flocigram/db-credentials" });
  const response = await secretsClient.send(command);
  const credentials = JSON.parse(response.SecretString);

  console.log("🔌 Lambda: Connecting to PostgreSQL...");
  dbPool = new Pool({
    // Inside the Lambda container, the DB is hosted on the isolated RDS container
    host: process.env.DB_HOST || "floci-rds-flocigram-db", 
    port: 5432,
    database: "flocigram_db",
    user: credentials.username,
    password: credentials.password,
    ssl: false 
  });

  // Self-healing: Reset pool on unexpected connection drops to allow clean reconnection
  dbPool.on('error', (err) => {
    console.error('⚠️ Unexpected PostgreSQL pool error:', err);
    dbPool = null;
  });

  return dbPool;
}

// Convert S3 stream to buffer
const streamToBuffer = async (stream) => {
  const chunks = [];
  for await (const chunk of stream) {
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
};

export const handler = async (event) => {
  console.log("🚀 Lambda Triggered by SQS Event");
  
  try {
    // 1. Initialize or reuse DB connection (Warm Start pattern)
    const pool = await getDbPool();

    // 2. Process each message in the SQS batch (usually just 1)
    for (const record of event.Records) {
      const messageBody = JSON.parse(record.body);
      const { postId, imageKey } = messageBody;

      console.log(`\n--------------------------------------------------`);
      console.log(`📥 [LAMBDA] PROCESSING NEW PHOTO`);
      console.log(`--------------------------------------------------`);
      console.log(`Post ID:   ${postId}`);
      console.log(`Image Key: ${imageKey}`);

      // 3. Download the original heavy image from S3
      const getCommand = new GetObjectCommand({
        Bucket: "flocigram-media-storage",
        Key: imageKey
      });
      const { Body } = await s3Client.send(getCommand);
      const originalBuffer = await streamToBuffer(Body);
      
      console.log(`🖼️  Downloaded image. Size: ${originalBuffer.length} bytes`);

      // 4. Resize and convert to WebP using sharp
      const thumbnailBuffer = await sharp(originalBuffer)
        .resize({ width: 800, withoutEnlargement: true })
        .webp({ quality: 80 })
        .toBuffer();

      console.log(`✂️  Resized image. New Size: ${thumbnailBuffer.length} bytes`);

      // 5. Upload the lightweight thumbnail back to S3
      const thumbnailKey = `thumbnails/${postId}.webp`;
      const putCommand = new PutObjectCommand({
        Bucket: "flocigram-media-storage",
        Key: thumbnailKey,
        Body: new Uint8Array(thumbnailBuffer),
        ContentType: "image/webp"
      });
      await s3Client.send(putCommand);
      
      console.log(`📤 Uploaded thumbnail to S3: ${thumbnailKey}`);

      // 6. Update the Database with the thumbnail key
      await pool.query(
        'UPDATE posts SET thumbnail_key = $1 WHERE id = $2',
        [thumbnailKey, postId]
      );
      
      console.log(`✅ Successfully updated database!`);
      console.log(`--------------------------------------------------\n`);
    }

    return { statusCode: 200, body: "Images processed successfully" };

  } catch (error) {
    console.error("❌ Lambda execution failed:", error);
    throw error; // Throwing the error tells SQS the message failed, so it can retry
  }
};
