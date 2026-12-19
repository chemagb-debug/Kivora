import { createPool, migrate } from './db.js';
const db = createPool(process.env.DATABASE_URL ?? '');
await migrate(db, console.log);
await db.end();
