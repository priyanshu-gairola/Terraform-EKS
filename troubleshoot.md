# EKS Terraform Project — Complete Troubleshooting Guide

## 1. Project Goal

The goal was to create an AWS EKS Kubernetes environment using Terraform.

The infrastructure consisted of:

* AWS VPC
* 2 Availability Zones
* Public subnets
* Private subnets
* Intra subnets
* NAT Gateway
* EKS cluster
* EKS managed node group
* VPC CNI
* CoreDNS
* kube-proxy
* IAM access for Kubernetes

The final architecture was:

```text
AWS
 |
VPC 10.0.0.0/16
 |
 +-----------------------+
 |                       |
AZ ap-south-1a       AZ ap-south-1b
 |                       |
Private subnet        Private subnet
10.0.1.0/24          10.0.2.0/24
 |                       |
EKS Node 1             EKS Node 2
10.0.1.5               10.0.2.78
 |
 +----------- EKS -----------+
              |
       Kubernetes Control Plane
              |
       +------+------+------+
       |      |      |
     CNI    CoreDNS kube-proxy
```

---

# 2. Initial Deployment

We used Terraform modules for VPC and EKS.

VPC module:

```hcl
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.6.1"
}
```

EKS module:

```hcl
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.24.0"

  kubernetes_version = "1.33"
}
```

The worker nodes were configured as:

```hcl
eks_managed_node_groups = {
  ngroup = {
    min_size     = 1
    max_size     = 4
    desired_size = 2

    instance_types = ["t3.micro"]
    capacity_type  = "ON_DEMAND"
  }
}
```

---

# 3. Problem 1 — Worker Nodes Were Not Joining Properly

## Symptom

During the earlier deployment, EC2 worker instances were created, but the EKS node group marked them unhealthy.

The important distinction was:

```text
EC2 instance created
        ↓
Instance running
        ↓
Node group unhealthy
        ↓
Node not successfully joining Kubernetes
```

Simply seeing EC2 instances in the AWS Console did not mean Kubernetes had successfully registered them.

---

# 4. How We Investigated the Node Problem

A worker node needs several things to work correctly:

```text
EC2
 ↓
IAM permissions
 ↓
Network connectivity
 ↓
EKS authentication
 ↓
Kubernetes networking
 ↓
Node registration
 ↓
Ready
```

We therefore looked at:

* EKS addons
* VPC CNI
* Private subnets
* NAT connectivity
* Node group configuration
* IAM
* Kubernetes node registration

One important component was the **VPC CNI**.

VPC CNI provides networking for Kubernetes workloads.

---

# 5. Fix — VPC CNI Before Worker Nodes

We changed the EKS addon configuration from a normal addon configuration to:

```hcl
addons = {
  vpc-cni = {
    most_recent    = true
    before_compute = true
  }

  kube-proxy = {
    most_recent = true
  }

  coredns = {
    most_recent = true
  }
}
```

The important setting was:

```hcl
before_compute = true
```

This tells the Terraform EKS module to create the VPC CNI addon before the worker-node compute resources.

The intended order became:

```text
EKS Cluster
     ↓
VPC CNI
     ↓
Worker Nodes
     ↓
Node Registration
     ↓
Ready
```

After applying the corrected configuration, the worker nodes successfully joined the cluster.

---

# 6. Verify Node Registration

After deployment we ran:

```bash
kubectl get nodes
```

The result was:

```text
NAME                                       STATUS
ip-10-0-1-5.ap-south-1.compute.internal    Ready
ip-10-0-2-78.ap-south-1.compute.internal   Ready
```

This was a major confirmation.

The original problem was that nodes weren't joining correctly.

Now:

```text
Node 1 → Ready
Node 2 → Ready
```

Therefore the node-registration problem was resolved.

---

# 7. Problem 2 — kubectl Authentication Error

After the infrastructure was successfully created, we tried:

```bash
kubectl get nodes
```

and initially received:

```text
the server has asked for the client to provide credentials
```

This was different from the previous node problem.

The cluster was running, but our local `kubectl` wasn't authorized to access the Kubernetes API.

---

# 8. Check AWS Authentication

First we checked whether AWS CLI authentication was working:

```bash
aws sts get-caller-identity
```

It returned:

```text
arn:aws:iam::265411104260:user/terra-practice
```

So our AWS CLI was authenticated as:

```text
terra-practice
```

---

# 9. Check EKS Token Generation

Next we checked whether AWS could generate an EKS authentication token:

```bash
aws eks get-token \
  --region ap-south-1 \
  --cluster-name Priyanshu-EKS
```

The command successfully returned an authentication token.

Therefore:

```text
AWS CLI authentication      → Working
EKS token generation        → Working
```

The problem was therefore not the AWS CLI credentials themselves.

---

# 10. Check EKS Access Entries

We checked:

```bash
aws eks list-access-entries \
  --cluster-name Priyanshu-EKS \
  --region ap-south-1
```

The `terra-practice` user was not present as an EKS access entry.

The cluster authentication mode was:

```text
API_AND_CONFIG_MAP
```

Therefore, we needed to give the IAM user Kubernetes access.

---

# 11. Fix — EKS Access Entry

We created an access entry for:

```text
arn:aws:iam::265411104260:user/terra-practice
```

Then associated:

```text
AmazonEKSClusterAdminPolicy
```

with cluster-wide scope.

Conceptually:

```text
IAM User
terra-practice
      ↓
EKS Access Entry
      ↓
AmazonEKSClusterAdminPolicy
      ↓
Kubernetes Cluster Access
```

After that:

```bash
kubectl get nodes
```

worked successfully.

---

# 12. Verify Kubernetes Authorization

We verified Kubernetes permissions with:

```bash
kubectl auth can-i get nodes
```

Result:

```text
yes
```

We also checked:

```bash
kubectl auth can-i get pods -A
kubectl auth can-i get namespaces
kubectl auth can-i get daemonsets -A
```

All returned:

```text
yes
```

The warning:

```text
resource 'nodes' is not namespace scoped
```

was normal.

Nodes are cluster-wide resources rather than namespace resources.

---

# 13. Problem 3 — EKS Console Showed "Unauthorized"

After fixing `kubectl`, the AWS EKS Console still showed:

```text
Unauthorized
```

inside the Node Group → Nodes section.

At first, this looked like the node group itself might be unhealthy.

However, the same Console page showed:

```text
Node Group Status: Active
Health Issues: 0
```

And Kubernetes showed:

```text
2 Nodes → Ready
```

Therefore the nodes themselves were healthy.

---

# 14. Check IAM Permissions

We checked the IAM user's attached policies:

```bash
aws iam list-attached-user-policies \
  --user-name terra-practice
```

It showed:

```text
AdministratorAccess
```

Therefore the IAM user already had broad AWS permissions.

We also checked whether the EKS Console-specific permission was allowed:

```bash
aws iam simulate-principal-policy \
  --policy-source-arn arn:aws:iam::265411104260:user/terra-practice \
  --action-names eks:AccessKubernetesApi
```

Result:

```text
EvalDecision: allowed
```

So `eks:AccessKubernetesApi` was not the problem.

---

# 15. Verify Kubernetes Permissions Again

We checked:

```bash
kubectl auth can-i get nodes
```

Result:

```text
yes
```

And:

```bash
kubectl auth can-i get pods -A
kubectl auth can-i get namespaces
kubectl auth can-i get daemonsets -A
```

All returned:

```text
yes
```

Therefore:

```text
AWS IAM permissions       → Good
EKS access entry          → Good
Kubernetes permissions    → Good
kubectl access            → Good
```

The remaining issue had to be related to which IAM identity was being used by the Console.

---

# 16. CloudShell Investigation

We tested the cluster from AWS CloudShell.

Initially:

```bash
kubectl get nodes
```

returned a DNS error:

```text
no such host
```

The endpoint CloudShell was trying to use was different from the current EKS endpoint.

We checked the real endpoint:

```bash
aws eks describe-cluster \
  --name Priyanshu-EKS \
  --region ap-south-1 \
  --query "cluster.endpoint"
```

It returned the current EKS endpoint.

We refreshed the CloudShell kubeconfig:

```bash
aws eks update-kubeconfig \
  --region ap-south-1 \
  --name Priyanshu-EKS
```

The DNS problem was then resolved.

However, CloudShell still returned:

```text
server has asked for the client to provide credentials
```

---

# 17. Find the CloudShell Identity

We ran:

```bash
aws sts get-caller-identity
```

inside CloudShell.

It showed:

```text
arn:aws:iam::265411104260:root
```

This was the important discovery.

Our EKS access entry was for:

```text
arn:aws:iam::265411104260:user/terra-practice
```

But CloudShell was using:

```text
arn:aws:iam::265411104260:root
```

These are different IAM principals.

Therefore:

```text
Laptop
  ↓
terra-practice
  ↓
EKS access entry
  ↓
kubectl works

CloudShell
  ↓
root
  ↓
No matching EKS access entry
  ↓
kubectl Unauthorized
```

We did not add the root user to EKS.

---

# 18. Final Console Problem Resolution

We then logged into the AWS Console using the **`terra-practice` IAM user** instead of the root account.

After logging in with the correct IAM identity:

```text
EKS → Priyanshu-EKS
       ↓
Node Group
       ↓
Nodes
```

the nodes became visible in the Console.

Therefore the final `Unauthorized` problem was caused by using the wrong IAM identity in the AWS Console.

---

# 19. Final Verification

## Check nodes

```bash
kubectl get nodes -o wide
```

Result:

```text
Node 1 → Ready
Node 2 → Ready
```

Both nodes had private IP addresses:

```text
10.0.1.5
10.0.2.78
```

---

## Check system pods

```bash
kubectl get pods -A
```

Result:

```text
aws-node      Running
aws-node      Running

coredns       Running
coredns       Running

kube-proxy    Running
kube-proxy    Running
```

This confirmed that the core Kubernetes networking and system components were healthy.

---

## Check node group

The AWS Console showed:

```text
Status: Active
Health Issues: 0
```

This confirmed that the managed node group was healthy.

---

# 20. Complete Troubleshooting Flow

The whole troubleshooting journey can be remembered like this:

```text
Terraform Apply
      ↓
EC2 instances created
      ↓
❌ Nodes initially unhealthy / not joining
      ↓
Investigated EKS addons + networking
      ↓
VPC CNI configured with before_compute = true
      ↓
Re-applied infrastructure
      ↓
✅ Nodes joined successfully
      ↓
kubectl get nodes
      ↓
❌ Credentials error
      ↓
aws sts get-caller-identity
      ↓
terra-practice identified
      ↓
aws eks get-token
      ↓
Token generation worked
      ↓
Checked EKS access entries
      ↓
terra-practice missing
      ↓
Created EKS access entry
      ↓
Associated AmazonEKSClusterAdminPolicy
      ↓
✅ kubectl works
      ↓
EKS Console
      ↓
❌ Unauthorized
      ↓
Checked IAM permissions
      ↓
AdministratorAccess → OK
      ↓
eks:AccessKubernetesApi → allowed
      ↓
Checked Kubernetes permissions
      ↓
kubectl auth can-i → yes
      ↓
Checked CloudShell identity
      ↓
CloudShell was using root
      ↓
Console was also using wrong identity
      ↓
Logged into Console as terra-practice
      ↓
✅ Nodes visible
      ↓
FINAL
2 Nodes Ready
Node Group Active
Health Issues 0
```

# 21. Final Lessons

### Lesson 1 — Terraform success is not enough

Always verify the actual infrastructure after `terraform apply`.

### Lesson 2 — EC2 creation does not mean Kubernetes registration

A worker node must authenticate, communicate with EKS, initialize networking, and register with Kubernetes.

### Lesson 3 — VPC CNI is important

The VPC CNI provides networking for Kubernetes workloads and was configured to be created before compute.

### Lesson 4 — AWS authentication and Kubernetes authorization are different

Having valid AWS credentials does not automatically mean the IAM identity can access Kubernetes.

### Lesson 5 — Always check the actual IAM identity

When you see an authentication problem, run:

```bash
aws sts get-caller-identity
```

This immediately tells you **who AWS thinks you are**.

### Lesson 6 — Don't trust one error message

The Console said:

```text
Unauthorized
```

but the node group was:

```text
Active
```

with:

```text
Health Issues: 0
```

and Kubernetes showed:

```text
2 × Ready
```

So we checked multiple layers before changing infrastructure.

---

# 22. Final Healthy State

```text
Terraform                  ✅
VPC                        ✅
Networking                 ✅
Private Subnets            ✅
NAT Gateway                ✅
EKS Cluster                ✅
Kubernetes 1.33            ✅
Managed Node Group          ✅
2 Worker Nodes              ✅
Nodes Ready                 ✅
VPC CNI                    ✅
CoreDNS                    ✅
kube-proxy                 ✅
IAM Authentication          ✅
Kubernetes Authorization    ✅
kubectl                     ✅
AWS Console                 ✅
Node Group Health Issues    0
```

## Final takeaway

The biggest lesson from this project wasn't just how to create an EKS cluster.

It was learning how to troubleshoot the chain:

```text
AWS Infrastructure
        ↓
Networking
        ↓
IAM
        ↓
EKS
        ↓
Worker Nodes
        ↓
Kubernetes Networking
        ↓
Node Registration
        ↓
Kubernetes Authentication
        ↓
Kubernetes Authorization
        ↓
Application Workloads
```

When something fails, troubleshoot **one layer at a time** instead of immediately destroying and recreating everything.
