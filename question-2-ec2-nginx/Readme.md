# Question 2 — EC2 Static Website Hosting (Nginx)

**Author:** Kshitiz Namdeo  
**Prefix used:** Kshitiz_Namdeo

## Brief approach
Launched an Amazon Linux 2 EC2 instance in the public subnet and used a user-data script to install and configure Nginx. Attached an IAM instance profile with AmazonSSMManagedInstanceCore to access the instance via Session Manager. Security Group allows HTTP (80) and restricts SSH to my IP.

## How to deploy (Terraform)
1. Edit variables or pass them on command line (provide your public_subnet_id).
2. Example:
```bash
terraform init
terraform apply -auto-approve -var="public_subnet_id=subnet-0abc1234" -var="my_ip=203.0.113.5/32" -var="prefix=Kshitiz_Namdeo"
