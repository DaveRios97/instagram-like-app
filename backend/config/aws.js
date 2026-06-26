import { S3Client } from "@aws-sdk/client-s3";
import { SQSClient } from "@aws-sdk/client-sqs";
import { SecretsManagerClient } from "@aws-sdk/client-secrets-manager";
import dotenv from "dotenv";

dotenv.config();

// When running inside Docker, AWS_ENDPOINT should be http://floci_local:4566
const awsConfig = {
  endpoint: process.env.AWS_ENDPOINT || "http://localhost:4566",
  region: process.env.AWS_REGION || "us-east-1",
  credentials: {
    accessKeyId: process.env.AWS_ACCESS_KEY_ID || "test",
    secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY || "test"
  },
  // forcePathStyle is critical for LocalStack/Floci to work properly with S3 buckets
  forcePathStyle: true
};

export const s3Client = new S3Client(awsConfig);
export const sqsClient = new SQSClient(awsConfig);
export const secretsClient = new SecretsManagerClient(awsConfig);
