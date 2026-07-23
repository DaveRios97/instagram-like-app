import express from 'express';
import cors from 'cors';
import { getDbPool } from './config/db.js';
import { s3Client, sqsClient } from './config/aws.js';
import { PutObjectCommand } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { SendMessageCommand } from '@aws-sdk/client-sqs';
import crypto from 'crypto';

const app = express();
app.use(cors());
app.use(express.json());

// ==========================================
// ALB SECURITY AUDIT MIDDLEWARE
// ==========================================
app.use((req, res, next) => {
  const host = req.headers['host'] || '';
  
  if (host.includes('elb.localhost') || host.startsWith('172.')) {
    console.log(`✅ [ALB Verified] Request routed by ALB | Host: ${host} | ${req.method} ${req.url}`);
  } else if (host === 'flocigram_backend:3000') {
    console.log(`🔵 [INTERNAL SSR] Safe Server-to-Server call | Host: ${host} | ${req.method} ${req.url}`);
  } else {
    console.log(`⚠️  [DIRECT ACCESS] Suspicious traffic bypassed ALB | Host: ${host} | ${req.method} ${req.url}`);
  }
  next();
});

const PORT = process.env.PORT || 3000;
const S3_BUCKET = 'flocigram-media-storage';

// In LocalStack/Floci, the default account ID is usually 000000000000
const AWS_ENDPOINT = process.env.AWS_ENDPOINT || 'http://localhost:4566';
const SQS_QUEUE_URL = `${AWS_ENDPOINT}/000000000000/flocigram-photo-queue`;

let dbPool;

// 1. Initialize Database on startup
getDbPool().then(pool => {
  dbPool = pool;
  app.listen(PORT, () => {
    console.log(`🚀 API Server running on port ${PORT}`);
  });
}).catch(err => {
  console.error("❌ Failed to start server due to DB connection issue", err);
  process.exit(1);
});

// ==========================================
// 2. ENDPOINTS
// ==========================================

// A. Identity (Login/Register simplified)
app.post('/users', async (req, res) => {
  const { username } = req.body;
  if (!username) return res.status(400).json({ error: "Username required" });

  try {
    // Check if user exists
    let result = await dbPool.query('SELECT id FROM users WHERE username = $1', [username]);
    
    if (result.rows.length === 0) {
      // Create user if not exists
      result = await dbPool.query(
        'INSERT INTO users (username) VALUES ($1) RETURNING id',
        [username]
      );
    }
    
    res.json({ id: result.rows[0].id });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: "Database error" });
  }
});

// B. Generate S3 Presigned URL for direct upload
app.get('/posts/upload-url', async (req, res) => {
  const { filename } = req.query;
  if (!filename) return res.status(400).json({ error: "Filename required" });

  try {
    const extension = filename.split('.').pop();
    const uniqueKey = `uploads/${crypto.randomUUID()}.${extension}`;

    const command = new PutObjectCommand({
      Bucket: S3_BUCKET,
      Key: uniqueKey,
      ContentType: `image/${extension === 'jpg' ? 'jpeg' : extension}`
    });

    // Generate a URL valid for 60 seconds
    let uploadUrl = await getSignedUrl(s3Client, command, { expiresIn: 60 });
    
    // Cloud Networking Fix: The backend AWS SDK generates the URL using its internal Docker DNS (floci_local).
    // But the browser is outside the Docker network. We must rewrite the URL to localhost so the browser can resolve it!
    uploadUrl = uploadUrl.replace('floci_local', 'localhost');
    
    res.json({ uploadUrl, key: uniqueKey });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: "Failed to generate presigned URL" });
  }
});

// C. Confirm Post and Trigger SQS
app.post('/posts', async (req, res) => {
  const { user_id, image_key } = req.body;
  if (!user_id || !image_key) return res.status(400).json({ error: "user_id and image_key required" });

  try {
    // 0. Verify user exists in database
    const userCheck = await dbPool.query('SELECT id FROM users WHERE id = $1', [user_id]);
    if (userCheck.rows.length === 0) {
      return res.status(400).json({ error: "User session expired or invalid. Please re-login." });
    }

    // 1. Save to Database
    const result = await dbPool.query(
      'INSERT INTO posts (user_id, image_key) VALUES ($1, $2) RETURNING id',
      [user_id, image_key]
    );
    const postId = result.rows[0].id;

    // 2. Send Event to SQS for asynchronous thumbnail processing
    const message = {
      postId: postId,
      imageKey: image_key
    };

    const sqsCommand = new SendMessageCommand({
      QueueUrl: SQS_QUEUE_URL,
      MessageBody: JSON.stringify(message)
    });

    await sqsClient.send(sqsCommand);
    console.log(`✉️ SQS message sent for post ${postId}`);

    res.status(201).json({ id: postId, message: "Post created and processing triggered" });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: "Failed to create post" });
  }
});

// D. Get Feed
app.get('/posts', async (req, res) => {
  try {
    // Join posts with users to get the author's username
    const query = `
      SELECT p.id, u.username, p.image_key, p.thumbnail_key, p.created_at
      FROM posts p
      JOIN users u ON p.user_id = u.id
      ORDER BY p.created_at DESC
    `;
    const result = await dbPool.query(query);
    res.json(result.rows);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: "Failed to fetch posts" });
  }
});
