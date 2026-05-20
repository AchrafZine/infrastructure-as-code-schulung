FROM node:18-alpine AS build

WORKDIR /app

# Copy package files
COPY package*.json ./

# Install dependencies (use npm install instead of npm ci)
RUN npm install

# Copy source code
COPY . .

# Build the Angular app
RUN npm run build -- --configuration=production

# Debug: List the dist directory to see where files are
RUN ls -la /app/dist/

# For Angular 17+ with application builder, files are in dist/frontend/browser/
# Copy from the correct location
RUN if [ -d "/app/dist/frontend/browser" ]; then \
      echo "Found browser directory, copying from there"; \
      ls -la /app/dist/frontend/browser/; \
    elif [ -d "/app/dist/frontend" ]; then \
      echo "Found frontend directory, copying from there"; \
      ls -la /app/dist/frontend/; \
    else \
      echo "ERROR: Build output not found!"; \
      exit 1; \
    fi

FROM nginx:alpine

# Copy the built Angular app - adjust path based on Angular version
COPY --from=build /app/dist/frontend/browser /usr/share/nginx/html

# Copy nginx configuration
COPY nginx.conf /etc/nginx/nginx.conf

EXPOSE 80

CMD ["nginx", "-g", "daemon off;"]