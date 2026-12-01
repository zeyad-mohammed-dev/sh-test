# ---------------------------------------------------------------- servers (EC2)

# the newest Ubuntu 24.04 image, read from the public AWS parameter store
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_key_pair" "deployer" {
  key_name   = "${var.project}-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

# ---- permission for the Kubernetes server to write pictures in the S3 bucket
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "k8s_s3" {
  statement {
    sid       = "ReadWriteImages"
    actions   = ["s3:PutObject", "s3:GetObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.images.arn}/*"]
  }

  statement {
    sid       = "ListBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.images.arn]
  }
}

resource "aws_iam_role" "k8s" {
  name               = "${var.project}-k8s"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy" "k8s_s3" {
  name   = "s3-images"
  role   = aws_iam_role.k8s.id
  policy = data.aws_iam_policy_document.k8s_s3.json
}

resource "aws_iam_instance_profile" "k8s" {
  name = "${var.project}-k8s"
  role = aws_iam_role.k8s.name
}

# ---- Kubernetes server (k3s). The store, Prometheus, Grafana and the GitHub Actions runner (the deploy job) run here.
resource "aws_instance" "k8s" {
  ami                    = data.aws_ssm_parameter.ubuntu.value
  instance_type          = var.k8s_instance_type
  key_name               = aws_key_pair.deployer.key_name
  subnet_id              = data.aws_subnets.default.ids[0]
  vpc_security_group_ids = [aws_security_group.k8s.id]
  iam_instance_profile   = aws_iam_instance_profile.k8s.name

  root_block_device {
    volume_size = 40
    volume_type = "gp3"
    encrypted   = true
  }

  # The pods read the AWS permission (S3) through the server. Hop limit 2 lets a container reach it.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  tags = {
    Name = "${var.project}-k8s"
    Role = "kubernetes"
  }
}
