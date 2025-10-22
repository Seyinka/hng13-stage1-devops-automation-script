#!/bin/bash

# ==========================
## Docker Deployment Script
# ==========================
set -e

# -----------------
# Logging Function
# -----------------
LOG_FILE="deployment_$(date +'%Y%m%d_%H%M%S').log"
exec > >(tee -a "$LOG_FILE") 2>&1
echo "Deployment started at $(date)"

# -----------------
# Error Handling
# -----------------
trap 'echo "An error occurred. Check the log file: $LOG_FILE"; exit 1' ERR

# -----------------
# Check Empty Function
# -----------------
check_empty() {
    if [ -z "$1" ]; then
        echo "Error: $2 cannot be empty."
        exit 1
    fi
}

# -----------------
# Cleanup Function
# -----------------
cleanup() {
    echo "Running cleanup..."
    ssh -i "$ssh_key_path" "$remote_server_user@$remote_server_ip" << EOF
set -e
CONTAINER_NAME="seyitan-flask-app"
IMAGE_NAME="\$CONTAINER_NAME:latest"

# Stop and remove container if exists
if docker ps -a | grep -q "\$CONTAINER_NAME"; then
    echo "Stopping and removing container \$CONTAINER_NAME..."
    docker rm -f "\$CONTAINER_NAME"
fi

# Remove Docker image if exists
if docker images | grep -q "\$CONTAINER_NAME"; then
    echo "Removing Docker image \$IMAGE_NAME..."
    docker rmi -f "\$IMAGE_NAME"
fi

# Remove Nginx config
NGINX_CONFIG="/etc/nginx/sites-available/\$CONTAINER_NAME"
if [ -f \$NGINX_CONFIG ]; then
    echo "Removing Nginx configuration for \$CONTAINER_NAME..."
    sudo rm -f \$NGINX_CONFIG
    sudo rm -f /etc/nginx/sites-enabled/\$CONTAINER_NAME
    sudo systemctl reload nginx
fi
EOF
    echo "Cleanup completed successfully."
    exit 0
}

# -----------------
# Check for --cleanup flag
# -----------------
if [[ "$1" == "--cleanup" ]]; then
    cleanup
fi

# -----------------
# Collect Parameters
# -----------------
read -p "Enter Git repository URL: " repo_url
check_empty "$repo_url" "Git repository URL"

read -s -p "Enter Personal Access Token (PAT): " pat
echo
check_empty "$pat" "Personal Access Token (PAT)"
export GIT_TOKEN="$pat"

read -p "Enter branch name (default: main): " default_branch
default_branch=${default_branch:-main}

read -p "Enter remote server username: " remote_server_user
check_empty "$remote_server_user" "Remote server username"

read -p "Enter remote server public IP address: " remote_server_ip
check_empty "$remote_server_ip" "Remote server public IP address"

read -p "Enter path to SSH private key: " ssh_key_path
check_empty "$ssh_key_path" "SSH private key path"
if [ ! -f "$ssh_key_path" ]; then
    echo "Error: SSH key not found at $ssh_key_path"
    exit 1
fi
chmod 400 "$ssh_key_path"

read -p "Enter container port (default: 8080): " container_port
container_port=${container_port:-8080}
check_empty "$container_port" "Container port"

# -----------------
# Repository Setup
# -----------------
echo "Cloning or updating the repository..."
repo_name=$(basename "$repo_url" .git)

if [ -d "$repo_name" ]; then
    echo "Directory $repo_name exists. Pulling latest changes..."
    git -C "$repo_name" pull origin "$default_branch"
else
    echo "Cloning repository..."
    git clone -b "$default_branch" "https://$GIT_TOKEN@${repo_url#https://}" "$repo_name"
fi

cd "$repo_name" || { echo "Error: Failed to enter directory $repo_name"; exit 1; }

# Verify Dockerfile exists
echo "Verifying Dockerfile exists..."
if [ ! -f Dockerfile ]; then
    echo "Error: Dockerfile not found in the repository."
    exit 1
fi
echo "Dockerfile found."

# Test SSH connection
echo "Testing SSH connection to $remote_server_user@$remote_server_ip..."
ssh -i "$ssh_key_path" "$remote_server_user@$remote_server_ip" "echo 'SSH connection successful'"

# -----------------
# Configure Remote Server
# -----------------
ssh -i "$ssh_key_path" "$remote_server_user@$remote_server_ip" << 'EOF_REMOTE'
set -e

echo "Updating system packages..."
sudo apt update -y
sudo apt upgrade -y

# Docker installation
if ! command -v docker &> /dev/null; then
    echo "Installing Docker..."
    sudo apt install -y docker.io
else
    echo "Docker already installed."
fi

# Nginx installation
if ! command -v nginx &> /dev/null; then
    echo "Installing Nginx..."
    sudo apt install -y nginx
else
    echo "Nginx already installed."
fi

# Add user to Docker group if not already added
if ! groups $USER | grep &>/dev/null "\bdocker\b"; then
    sudo usermod -aG docker $USER
fi

# Enable and start services
sudo systemctl enable docker
sudo systemctl start docker
sudo systemctl enable nginx
sudo systemctl start nginx

echo "Docker version: $(docker --version)"
echo "Nginx version: $(nginx -v)"
EOF_REMOTE

# -----------------
# Deploy Dockerized App
# -----------------
rsync -avz -e "ssh -i $ssh_key_path" ./ "$remote_server_user@$remote_server_ip:~/$(basename "$repo_name")/"

ssh -i "$ssh_key_path" "$remote_server_user@$remote_server_ip" << EOF
set -e
cd ~/$(basename "$repo_name") || exit 1

CONTAINER_NAME="seyitan-flask-app"
IMAGE_NAME="\$CONTAINER_NAME:latest"

# Stop and remove existing container if exists
docker rm -f "\$CONTAINER_NAME" 2>/dev/null || true

# Remove existing Docker image
docker rmi -f "\$IMAGE_NAME" 2>/dev/null || true

echo "Building Docker image..."
docker build -t "\$IMAGE_NAME" .

echo "Running new Docker container..."
docker run -d --name "\$CONTAINER_NAME" -p "$container_port:$container_port" "\$IMAGE_NAME"

echo "Deployment completed successfully."
docker ps | grep "\$CONTAINER_NAME"
EOF

# -----------------
# Configure Nginx as Reverse Proxy
# -----------------
NGINX_CONFIG="/etc/nginx/sites-available/seyitan-flask-app"

ssh -i "$ssh_key_path" "$remote_server_user@$remote_server_ip" << EOF
set -e

# Remove default Nginx site to avoid port conflicts
if [ -f /etc/nginx/sites-enabled/default ]; then
    echo "Removing default Nginx config to prevent conflicts..."
    sudo rm /etc/nginx/sites-enabled/default
fi

# Backup existing Nginx config if it exists
if [ -f $NGINX_CONFIG ]; then
    echo "Backing up existing Nginx config..."
    sudo cp $NGINX_CONFIG $NGINX_CONFIG.bak_\$(date +%s)
fi

echo "Creating Nginx reverse proxy configuration..."
sudo bash -c "cat > $NGINX_CONFIG" <<'EOL'
server {
    listen 80;
    server_name _;

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }

    # SSL Placeholder (optional future use)
    # listen 443 ssl;
    # ssl_certificate /etc/letsencrypt/live/yourdomain/fullchain.pem;
    # ssl_certificate_key /etc/letsencrypt/live/yourdomain/privkey.pem;
}
EOL

sudo ln -sf $NGINX_CONFIG /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl reload nginx
EOF

echo "Nginx reverse proxy configured successfully."

# -----------------
# Validate Deployment
# -----------------
echo "Validating deployment..."
ssh -i "$ssh_key_path" "$remote_server_user@$remote_server_ip" << EOF
set -e

CONTAINER_NAME="seyitan-flask-app"

# Checking if Docker service is running
systemctl is-active --quiet docker && echo "Docker service is running." || { echo "Docker not running"; exit 1; }

# Checking if container is running
docker ps | grep -q "\$CONTAINER_NAME" && echo "Container \$CONTAINER_NAME is running." || { echo "Container not running"; exit 1; }

# Checking if Nginx service is running
systemctl is-active --quiet nginx && echo "Nginx is running." || { echo "Nginx not running"; exit 1; }

# Checking if app endpoint is reachable
curl -s --head http://localhost:$container_port | grep "200 OK" > /dev/null && echo "App endpoint reachable." || { echo "App endpoint not reachable"; exit 1; }

# Checking if Nginx proxy is working
curl -s --head http://$remote_server_ip | grep "200 OK" > /dev/null && echo "Nginx proxy working." || { echo "Nginx proxy not working"; exit 1; }
EOF

echo "Deployment finished successfully!"
