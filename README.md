# 🚀 AWS EKS Cluster with Terraform

Infrastructure-as-Code project to provision an **Amazon EKS Kubernetes cluster on AWS using Terraform**.

The project focuses on building the underlying AWS infrastructure, connecting Kubernetes worker nodes to the cluster, configuring essential Kubernetes addons, and troubleshooting real deployment and authentication issues.

> **Note:** This is a hands-on learning project. AWS resources are created only when needed and destroyed afterward to control costs.

---

## 📌 What is this project?

In simple terms, this project creates a Kubernetes environment on AWS without manually building every component through the AWS Console.

Instead, Terraform acts as the **blueprint**.

```text
Terraform Code
      │
      ▼
     AWS
      │
      ├── VPC
      ├── Subnets
      ├── NAT Gateway
      ├── EKS Cluster
      ├── Worker Nodes
      └── EKS Add-ons
```

The final environment contains:

* An AWS VPC
* Public, private and intra subnets
* Two Availability Zones
* NAT Gateway
* Amazon EKS cluster
* EKS Managed Node Group
* Two worker nodes
* VPC CNI
* CoreDNS
* kube-proxy
* IAM/EKS access configuration

---

# 🏗️ Architecture

```text
                         AWS
                          │
                    ┌───────────┐
                    │    VPC    │
                    │10.0.0.0/16│
                    └─────┬─────┘
                          │
             ┌────────────┴────────────┐
             │                         │
       ap-south-1a               ap-south-1b
             │                         │
       ┌─────┴─────┐             ┌─────┴─────┐
       │           │             │           │
    Public      Private       Public      Private
    Subnet      Subnet       Subnet      Subnet
       │           │             │           │
       │       EKS Node 1        │       EKS Node 2
       │       10.0.1.x           │       10.0.2.x
       │           │             │           │
       └───────────┴──────┬──────┴───────────┘
                          │
                    Amazon EKS
                          │
                ┌─────────┴─────────┐
                │                   │
          Kubernetes            Worker Nodes
          Control Plane          (Managed)
                │
        ┌───────┼────────┐
        │       │        │
      VPC CNI CoreDNS kube-proxy
```

---

# 🌐 Network Design

The VPC uses:

```text
VPC CIDR:
10.0.0.0/16
```

Two Availability Zones:

```text
ap-south-1a
ap-south-1b
```

### Public Subnets

```text
10.0.101.0/24
10.0.102.0/24
```

### Private Subnets

```text
10.0.1.0/24
10.0.2.0/24
```

The EKS worker nodes run inside these private subnets.

### Intra Subnets

```text
10.0.5.0/24
10.0.6.0/24
```

These are used for EKS control-plane networking.

The configuration is defined in `locals.tf`.

---

# ☸️ Amazon EKS

Amazon EKS is AWS's managed Kubernetes service.

Instead of manually managing the Kubernetes control plane, AWS manages it for us.

```text
AWS manages
     │
     ▼
Kubernetes Control Plane
     
We configure/manage
     │
     ▼
Worker Nodes
     │
     ▼
Applications
```

This project uses:

```text
Kubernetes Version: 1.33
EKS Terraform Module: 21.24.0
```

The EKS configuration uses the official `terraform-aws-modules/eks` module.

---

# 🖥️ Worker Nodes

The cluster uses an **EKS Managed Node Group**.

Current configuration:

```text
Minimum nodes: 1
Desired nodes: 2
Maximum nodes: 3

Instance type: t3.small
Capacity: ON_DEMAND
```

The desired state is therefore:

```text
EKS
 │
 └── Managed Node Group
       ├── Worker Node 1
       └── Worker Node 2
```

EKS manages the lifecycle of these worker nodes.

---

# 🔌 Kubernetes Add-ons

Three core EKS add-ons are configured.

## VPC CNI

VPC CNI provides networking for Kubernetes pods.

```text
Pod
 │
 ▼
VPC CNI
 │
 ▼
AWS VPC Networking
```

The project intentionally configures the CNI to be created **before worker-node compute resources**:

```hcl
vpc-cni = {
  most_recent    = true
  before_compute = true
}
```

This became important during troubleshooting when worker nodes were not initially joining the cluster correctly.

---

## CoreDNS

CoreDNS provides DNS resolution inside Kubernetes.

It allows workloads to communicate using Kubernetes service names rather than relying only on IP addresses.

---

## kube-proxy

kube-proxy helps Kubernetes route traffic between services and workloads.

These are standard components required for a functioning Kubernetes environment.

---

# 🧱 Terraform Structure

The project uses reusable Terraform modules rather than manually defining every AWS resource.

## VPC

```hcl
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.6.1"
}
```

The VPC module creates the networking foundation including subnets, routing and NAT Gateway.

## EKS

```hcl
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.24.0"
}
```

The EKS module creates the Kubernetes cluster, managed node group and required supporting AWS resources.

## AWS Provider

The project requires:

```hcl
aws = {
  source  = "hashicorp/aws"
  version = ">= 6.52"
}
```

This keeps the AWS provider compatible with the selected VPC and EKS module versions.

---

# 📁 Repository Structure

```text
Terraform-EKS/
│
├── eks.tf          # EKS cluster, addons and managed node group
├── vpc.tf          # VPC and networking
├── locals.tf       # Region, CIDRs, AZs and cluster configuration
├── provider.tf     # AWS provider configuration
├── terraform.tf    # Terraform/provider requirements
├── .gitignore      # Terraform files excluded from Git
└── README.md       # Project documentation
```

---

# 🚀 Deployment

## 1. Initialize Terraform

```bash
terraform init
```

This downloads the required Terraform providers and modules.

---

## 2. Validate the configuration

```bash
terraform validate
```

Expected:

```text
Success! The configuration is valid.
```

---

## 3. Review the plan

```bash
terraform plan
```

This shows what Terraform intends to create.

Always review the plan before applying infrastructure.

---

## 4. Create the infrastructure

```bash
terraform apply
```

Confirm with:

```text
yes
```

Terraform then creates the AWS infrastructure.

---

# 🔑 Configure kubectl

After the cluster is created:

```bash
aws eks update-kubeconfig \
  --region ap-south-1 \
  --name Priyanshu-EKS
```

Then verify:

```bash
kubectl get nodes
```

Expected:

```text
NAME                                       STATUS
ip-10-0-x-x.ap-south-1.compute.internal    Ready
ip-10-0-x-x.ap-south-1.compute.internal    Ready
```

---

# 🔍 Verification

Terraform successfully completing does **not** automatically mean Kubernetes is healthy.

The infrastructure was verified at multiple levels.

## Check EKS

```bash
aws eks describe-cluster \
  --name Priyanshu-EKS \
  --region ap-south-1 \
  --query "cluster.status"
```

Expected:

```text
ACTIVE
```

---

## Check worker nodes

```bash
kubectl get nodes
```

Expected:

```text
Ready
Ready
```

---

## Check detailed node information

```bash
kubectl get nodes -o wide
```

This verifies:

* Node status
* Private IP
* Kubernetes version
* Operating system
* Container runtime

---

## Check system pods

```bash
kubectl get pods -A
```

Expected important components:

```text
aws-node       Running
coredns        Running
kube-proxy     Running
```

---

# 🐛 Troubleshooting Journey

This project was not simply:

```text
terraform apply → success
```

Several real issues were encountered and diagnosed.

---

## 🔴 Issue 1 — Worker Nodes Were Not Joining Correctly

### Symptom

EC2 worker instances were being created, but the EKS node group considered them unhealthy.

In simple terms:

```text
EC2 instance
     │
     ▼
Created successfully
     │
     ▼
❌ Not becoming a healthy Kubernetes node
```

### Investigation

We checked:

* EKS addons
* VPC CNI
* Private subnet configuration
* NAT connectivity
* Worker-node configuration
* Node registration

The VPC CNI was especially important because it provides networking for Kubernetes workloads.

### Fix

The VPC CNI addon was configured with:

```hcl
vpc-cni = {
  most_recent    = true
  before_compute = true
}
```

This ensures the CNI addon is created before compute resources.

### Result

After redeployment:

```text
Node 1 → Ready
Node 2 → Ready
```

The node group became:

```text
Status: Active
Health Issues: 0
```

### Lesson

Creating an EC2 instance does not automatically mean it has successfully joined Kubernetes.

A worker node must:

```text
Start
 ↓
Authenticate
 ↓
Initialize networking
 ↓
Connect to EKS
 ↓
Register with Kubernetes
 ↓
Become Ready
```

---

# 🔐 Issue 2 — kubectl Authentication Failed

After the cluster was created, this command failed:

```bash
kubectl get nodes
```

with:

```text
the server has asked for the client to provide credentials
```

### Investigation

First we checked the AWS identity:

```bash
aws sts get-caller-identity
```

The IAM identity was:

```text
terra-practice
```

Then we checked EKS token generation:

```bash
aws eks get-token \
  --region ap-south-1 \
  --cluster-name Priyanshu-EKS
```

Token generation worked.

So:

```text
AWS authentication → Working
EKS token → Working
Kubernetes authorization → Problem
```

### Check EKS access

We checked EKS access entries and found that the IAM user did not have an access entry.

### Fix

An EKS access entry was created for the IAM user and associated with:

```text
AmazonEKSClusterAdminPolicy
```

After that:

```bash
kubectl get nodes
```

worked.

### Lesson

AWS authentication and Kubernetes authorization are different things.

Having valid AWS credentials does not automatically mean the IAM identity has permission to access Kubernetes resources.

---

# ⚠️ Issue 3 — AWS Console Showed "Unauthorized"

Even after `kubectl` started working, the EKS Console initially showed:

```text
Unauthorized
```

in the Node Group → Nodes section.

### Investigation

We checked the actual cluster:

```text
Node Group → Active
Health Issues → 0
```

We checked Kubernetes:

```bash
kubectl get nodes
```

Result:

```text
2 × Ready
```

So the nodes were healthy.

We then checked IAM permissions and Kubernetes permissions.

The IAM user had:

```text
AdministratorAccess
```

and:

```text
AmazonEKSClusterAdminPolicy
```

We also verified:

```bash
kubectl auth can-i get nodes
```

Result:

```text
yes
```

So the Kubernetes permissions were correct.

### Root cause

The AWS Console session was using a different IAM identity.

The EKS access entry had been created for:

```text
terra-practice
```

but the Console/CloudShell session was operating as:

```text
root
```

These are different IAM principals.

### Fix

We logged into the AWS Console using the authorized IAM user:

```text
terra-practice
```

After logging in with the correct IAM identity, the EKS Console was able to display the Kubernetes nodes.

### Lesson

When troubleshooting AWS authentication problems, always check:

```bash
aws sts get-caller-identity
```

It tells you **which IAM identity is actually being used**.

---

# 🧪 Final Verification Result

The final deployment was successfully verified.

```text
EKS Cluster                 ✅ Active
Node Group                  ✅ Active
Node Group Health Issues    ✅ 0
Worker Nodes                ✅ 2
Node Status                 ✅ Ready
VPC CNI                     ✅ Running
CoreDNS                     ✅ Running
kube-proxy                  ✅ Running
kubectl Access              ✅ Working
AWS Console Access          ✅ Working
```

---

# 🧠 What This Project Taught Me

The biggest learning from this project was not just writing Terraform.

It was understanding how the different layers depend on each other.

```text
Terraform
   ↓
AWS Networking
   ↓
IAM
   ↓
EKS
   ↓
Worker Nodes
   ↓
VPC CNI
   ↓
Node Registration
   ↓
Kubernetes Authentication
   ↓
Kubernetes Authorization
   ↓
Applications
```

### Key lessons

* Terraform creating resources does not guarantee the application environment is healthy.
* EC2 instances can be running while Kubernetes nodes are still unhealthy.
* VPC CNI is critical for Kubernetes networking.
* AWS IAM authentication and Kubernetes authorization are separate concepts.
* `aws sts get-caller-identity` is useful when debugging AWS access issues.
* `kubectl get nodes` is one of the first checks to perform after EKS deployment.
* Troubleshooting should be done layer-by-layer instead of immediately destroying and recreating infrastructure.

---

# 💰 Cost Consideration

This project uses AWS resources that can incur charges, especially:

* NAT Gateway
* EKS cluster
* EC2 worker nodes
* Other associated networking resources

For learning purposes, the infrastructure was destroyed after successful validation:

```bash
terraform destroy
```

Terraform state was also verified afterward:

```bash
terraform state list
```

An empty state confirmed that Terraform was no longer tracking any managed AWS resources.

> **Important:** Always verify your AWS Console after destroying infrastructure to ensure no billable resources remain.

---

# 🔮 Future Improvements

Possible next steps for this project:

* Deploy an application to the cluster
* Create Kubernetes Services
* Configure Ingress
* Use AWS Load Balancer Controller
* Add Helm
* Add Horizontal Pod Autoscaling
* Add Prometheus and Grafana
* Integrate Amazon ECR
* Build a CI/CD pipeline with GitHub Actions
* Add Terraform remote state using S3
* Separate dev/staging/prod environments
* Use IAM roles for Kubernetes workloads

---

# 🛠️ Technologies Used

| Technology | Purpose                        |
| ---------- | ------------------------------ |
| AWS        | Cloud platform                 |
| Terraform  | Infrastructure as Code         |
| Amazon VPC | Network infrastructure         |
| Amazon EKS | Managed Kubernetes             |
| EC2        | Kubernetes worker nodes        |
| Kubernetes | Container orchestration        |
| VPC CNI    | Pod networking                 |
| CoreDNS    | Kubernetes DNS                 |
| kube-proxy | Kubernetes service networking  |
| AWS IAM    | Authentication and permissions |
| kubectl    | Kubernetes command-line tool   |
| Git        | Version control                |

---

# 👨‍💻 Project Outcome

This project demonstrates the ability to:

* Build AWS infrastructure using Terraform
* Design a multi-AZ VPC
* Deploy Amazon EKS
* Configure managed worker nodes
* Configure Kubernetes system addons
* Understand private-subnet worker-node architecture
* Troubleshoot EKS node registration
* Troubleshoot AWS/Kubernetes authentication
* Diagnose IAM identity problems
* Validate infrastructure using both AWS CLI and kubectl
* Destroy infrastructure safely after testing

The main objective was not just to make the cluster work, but to **understand why each component exists and how to troubleshoot it when something goes wrong.**


