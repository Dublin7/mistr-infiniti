#!/data/data/com.termux/files/usr/bin/bash
set -e

# Create root folder
mkdir -p mistr-infiniti
cd mistr-infiniti

# --- Root files ---
cat > .env.example <<'EOF'
OPENAI_API_KEY=
DATABASE_URL=postgresql://postgres:postgres@postgres:5432/mistr_infiniti?schema=public
REDIS_URL=redis://redis:6379
SESSION_SECRET=replace_me
NODE_ENV=development
DEFAULT_MODEL=gpt-4o-mini
PORT=4000
WEB_PORT=5173
RATE_LIMIT_WINDOW_MS=60000
RATE_LIMIT_MAX=60
EOF

cat > docker-compose.yml <<'EOF'
version: "3.9"

services:
  postgres:
    image: postgres:15
    environment:
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: mistr_infiniti
    ports:
      - "5432:5432"
    volumes:
      - dbdata:/var/lib/postgresql/data

  redis:
    image: redis:7
    ports:
      - "6379:6379"
    command: ["redis-server", "--appendonly", "yes"]
    volumes:
      - redisdata:/data

  server:
    build: ./server
    depends_on:
      - postgres
      - redis
    environment:
      OPENAI_API_KEY: ${OPENAI_API_KEY}
      DATABASE_URL: ${DATABASE_URL}
      REDIS_URL: ${REDIS_URL}
      SESSION_SECRET: ${SESSION_SECRET}
      NODE_ENV: ${NODE_ENV}
      DEFAULT_MODEL: ${DEFAULT_MODEL}
      PORT: ${PORT}
      RATE_LIMIT_WINDOW_MS: ${RATE_LIMIT_WINDOW_MS}
      RATE_LIMIT_MAX: ${RATE_LIMIT_MAX}
      CORS_ORIGIN: http://localhost:${WEB_PORT}
    ports:
      - "${PORT}:4000"
    volumes:
      - ./server:/app
      - /app/node_modules

  web:
    build: ./web
    depends_on:
      - server
    environment:
      VITE_API_BASE: http://localhost:${PORT}
      VITE_WS_URL: http://localhost:${PORT}
    ports:
      - "${WEB_PORT}:5173"
    volumes:
      - ./web:/app
      - /app/node_modules

volumes:
  dbdata:
  redisdata:
EOF

cat > .gitignore <<'EOF'
node_modules
dist
.env
*.log
EOF

# --- Server side ---
mkdir -p server/prisma server/src/{routes,agents}

cat > server/Dockerfile <<'EOF'
FROM node:20-alpine
WORKDIR /app
COPY package.json pnpm-lock.yaml* package-lock.json* yarn.lock* ./
RUN npm i -g pnpm && pnpm i --frozen-lockfile || npm i
COPY prisma ./prisma
COPY tsconfig.json ./
COPY src ./src
RUN npx prisma generate
EXPOSE 4000
CMD ["sh", "-c", "npx prisma migrate deploy && node -r ts-node/register src/index.ts"]
EOF

cat > server/package.json <<'EOF'
{
  "name": "mistr-infiniti-server",
  "version": "1.0.0",
  "type": "module",
  "scripts": {
    "dev": "ts-node src/index.ts",
    "build": "tsc",
    "start": "node dist/index.js",
    "prisma:dev": "prisma migrate dev",
    "prisma:deploy": "prisma migrate deploy",
    "prisma:studio": "prisma studio"
  },
  "dependencies": {
    "@prisma/client": "^5.18.0",
    "bullmq": "^5.9.0",
    "compression": "^1.7.4",
    "cors": "^2.8.5",
    "dotenv": "^16.4.5",
    "express": "^4.19.2",
    "express-rate-limit": "^7.3.1",
    "helmet": "^7.1.0",
    "http-status-codes": "^2.3.0",
    "jsonwebtoken": "^9.0.2",
    "morgan": "^1.10.0",
    "openai": "^4.56.0",
    "socket.io": "^4.7.5",
    "zod": "^3.23.8"
  },
  "devDependencies": {
    "prisma": "^5.18.0",
    "ts-node": "^10.9.2",
    "typescript": "^5.4.5"
  }
}
EOF

cat > server/tsconfig.json <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "NodeNext",
    "moduleResolution": "NodeNext",
    "esModuleInterop": true,
    "forceConsistentCasingInFileNames": true,
    "strict": true,
    "skipLibCheck": true,
    "outDir": "dist"
  },
  "include": ["src/**/*"]
}
EOF

cat > server/prisma/schema.prisma <<'EOF'
generator client {
  provider = "prisma-client-js"
}

datasource db {
  provider = "postgresql"
  url      = env("DATABASE_URL")
}

model User {
  id           String   @id @default(cuid())
  createdAt    DateTime @default(now())
  updatedAt    DateTime @updatedAt
  name         String?
  email        String?  @unique
  apiKeyEnc    String?
  conversations Conversation[]
}

model Conversation {
  id           String     @id @default(cuid())
  createdAt    DateTime   @default(now())
  updatedAt    DateTime   @updatedAt
  title        String?
  userId       String?
  user         User?      @relation(fields: [userId], references: [id])
  parentId     String?
  parent       Conversation? @relation("Thread", fields: [parentId], references: [id])
  children     Conversation[] @relation("Thread")
  settings     Json?
  messages     Message[]
  agentRuns    AgentRun[]
  memories     Memory[]
  tokenUsages  TokenUsage[]
}

model Message {
  id             String   @id @default(cuid())
  createdAt      DateTime @default(now())
  role           String
  agentName      String?
  content        String
  conversationId String
  conversation   Conversation @relation(fields: [conversationId], references: [id])
}

model AgentRun {
  id             String   @id @default(cuid())
  createdAt      DateTime @default(now())
  agentName      String
  conversationId String
  conversation   Conversation @relation(fields: [conversationId], references: [id])
}

model Memory {
  id             String   @id @default(cuid())
  createdAt      DateTime @default(now())
  content        String
  conversationId String
  conversation   Conversation @relation(fields: [conversationId], references: [id])
}

model TokenUsage {
  id             String   @id @default(cuid())
  createdAt      DateTime @default(now())
  tokens         Int
  costUsd        Float
  conversationId String
  conversation   Conversation @relation(fields: [conversationId], references: [id])
}
EOF

# Placeholder server src files
touch server/src/{index.ts,env.ts,openai.ts,security.ts,db.ts,cost.ts,websocket.ts,queue.ts,orchestrator.ts}
touch server/src/routes/{conversations.ts,agents.ts,health.ts,exportImport.ts,settings.ts}
touch server/src/agents/{definitions.ts,prompts.ts,memoryBank.ts,quality.ts,planner.ts,validator.ts,optimizer.ts,types.ts}

# --- Web client ---
mkdir -p web/src/components
touch web/{Dockerfile,index.html,package.json,vite.config.ts}
touch web/src/{main.tsx,App.tsx,api.ts,store.ts,styles.css}
touch web/src/components/{Chat.tsx,AgentStatus.tsx,MessageBubble.tsx,Header.tsx,Settings.tsx,TokenUsage.tsx,ThreadList.tsx,Footer.tsx}

echo "✅ Project scaffold created. Next steps:"
echo "cd mistr-infiniti"
echo "git init && git branch -m main"
echo "git remote add origin https://github.com/Dublin7/mistr-infiniti.git"
echo "git add . && git commit -m 'Initial structure'"
echo "git push -u origin main"
