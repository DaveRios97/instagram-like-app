import pg from "pg";
import { GetSecretValueCommand } from "@aws-sdk/client-secrets-manager";
import { secretsClient } from "./aws.js";
import dotenv from "dotenv";

dotenv.config();

const { Pool } = pg;

export async function getDbPool() {
  try {
    console.log("🔒 Fetching database credentials from AWS Secrets Manager...");
    
    // 1. Fetch the credentials securely
    const command = new GetSecretValueCommand({ SecretId: "floci/instagram/db-credentials" });
    const response = await secretsClient.send(command);
    
    // The secret string is stored as JSON
    const credentials = JSON.parse(response.SecretString);

    console.log("🔌 Connecting to PostgreSQL...");
    
    // 2. Initialize the Postgres Pool using the fetched credentials
    const pool = new Pool({
      host: process.env.DB_HOST || "localhost", 
      port: 5432,
      database: "instagram_db", // The DB we will create in Floci RDS
      user: credentials.username,
      password: credentials.password,
      ssl: false // SSL disabled for local emulator environment
    });

    // 3. Test the connection
    await pool.query('SELECT 1');
    console.log("✅ Successfully connected to the database!");

    return pool;
  } catch (error) {
    console.error("❌ Failed to initialize database connection:", error);
    throw error;
  }
}
