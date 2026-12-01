# ---------------------------------------------------------------- S3 bucket for the product pictures

# S3 bucket names are unique in the whole world, so we add random letters
resource "random_id" "bucket" {
  byte_length = 4
}

resource "aws_s3_bucket" "images" {
  bucket        = "${var.project}-images-${random_id.bucket.hex}"
  force_destroy = true # "terraform destroy" deletes the bucket even if it has pictures
}

resource "aws_s3_bucket_ownership_controls" "images" {
  bucket = aws_s3_bucket.images.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# the pictures must be readable by browsers, so we allow public READ policies (not public write)
resource "aws_s3_bucket_public_access_block" "images" {
  bucket = aws_s3_bucket.images.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = false
  restrict_public_buckets = false
}

data "aws_iam_policy_document" "public_read" {
  statement {
    sid       = "PublicReadPictures"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.images.arn}/products/*", "${aws_s3_bucket.images.arn}/categories/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }
}

resource "aws_s3_bucket_policy" "images" {
  bucket     = aws_s3_bucket.images.id
  policy     = data.aws_iam_policy_document.public_read.json
  depends_on = [aws_s3_bucket_public_access_block.images]
}
