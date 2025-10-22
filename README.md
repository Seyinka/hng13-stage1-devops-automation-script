#   DevOps Intern Stage 1 Task — Automated Deployment Bash Script

## Overview
This project automates the deployment of a Flask web application on a remote Ubuntu server using **Bash scripting**.  
The script (`deploy.sh`) handles cloning the repository, building and running a Docker container, configuring **Nginx** as a reverse proxy, and verifying that the app is running.

---

## Features
- Collects user inputs (repo URL, PAT, SSH details, etc.)
- Clones the specified GitHub repository and branch
- Builds the Docker image and runs the Flask app container
- Sets up Nginx to reverse proxy traffic to the container
- Performs health checks for Docker, Nginx, and the Flask app
- Logs all deployment actions to timestamped files

---

##  Prerequisites
Before running the script, ensure you have:
- An Ubuntu server (e.g., AWS EC2)
- Docker and Nginx installed
- A Flask app with a valid Dockerfile
- A GitHub Personal Access Token (PAT)
- SSH access to the remote server via a `.pem` key

---

## Usage
1. Clone this repository:
   ```bash
   git clone <your-repo-url>
   cd  <your-cloned-folder>
1. Make script executable:
    ```bash
    chmod +x deploy.sh
1. Run script:
    ```bash
    ./deploy.sh
1. Provide the required details when prompted.
1. After completion,  your app should ber accessible through:
    ```bash
    http://<your-remote-server-public-ip>

## Author
**Seyitan Oluwaseitan**

**DevOps Intern | HNG Internship - Stage 1**

**DevOps Intern Stage 1 Task — Automated Deployment Bash Script**

**Repo Cloned**:  [Click here to see repo](https://github.com/Seyinka/seyitan-flask-blog.git)
