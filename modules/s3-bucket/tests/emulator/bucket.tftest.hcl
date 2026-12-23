# Runs only through `make test-local`, which exports the emulator endpoint and
# credentials. Never run it with real AWS credentials.
provider "aws" {
  region                      = "us-east-1"
  s3_use_path_style           = true
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
}

variables {
  bucket_name = "example-emulator-test-bucket"
  tags        = { Environment = "test", Owner = "platform" }
}

run "bucket_is_private_and_encrypted" {
  command = apply

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.this.block_public_acls,
      aws_s3_bucket_public_access_block.this.block_public_policy,
      aws_s3_bucket_public_access_block.this.ignore_public_acls,
      aws_s3_bucket_public_access_block.this.restrict_public_buckets,
    ])
    error_message = "Bucket must be private."
  }

  assert {
    condition = anytrue([
      for r in aws_s3_bucket_server_side_encryption_configuration.this.rule :
      r.apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
    ])
    error_message = "Bucket must be encrypted."
  }

  assert {
    condition     = output.id == var.bucket_name && can(regex("^arn:aws:s3:::", output.arn))
    error_message = "Outputs id and arn must describe the bucket."
  }
}
