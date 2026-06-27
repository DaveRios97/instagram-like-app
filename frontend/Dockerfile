FROM node:22-alpine

WORKDIR /app

# Copy package files and install dependencies
COPY package.json package-lock.json* ./
RUN npm install

# Copy project files
COPY . .

# Expose Astro default port
EXPOSE 4321

# Run Astro dev server and bind to all network interfaces so it's accessible from the host
CMD ["npm", "run", "dev", "--", "--host"]
