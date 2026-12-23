mock_provider "aws" {}

variables {
  bucket_name = "example-unit-test-bucket"
  tags        = { Environment = "test", Owner = "platform" }
}

run "bucket_is_private_encrypted_and_versioned" {
  command = plan

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.this.block_public_acls,
      aws_s3_bucket_public_access_block.this.block_public_policy,
      aws_s3_bucket_public_access_block.this.ignore_public_acls,
      aws_s3_bucket_public_access_block.this.restrict_public_buckets,
    ])
    error_message = "All four public access block settings must be on."
  }

  assert {
    condition = anytrue([
      for r in aws_s3_bucket_server_side_encryption_configuration.this.rule :
      r.apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
    ])
    error_message = "Server-side encryption must be configured."
  }

  assert {
    condition     = aws_s3_bucket_versioning.this.versioning_configuration[0].status == "Enabled"
    error_message = "Versioning must be enabled."
  }

  assert {
    condition     = aws_s3_bucket.this.tags["Owner"] == "platform"
    error_message = "Tags must reach the bucket."
  }
}

run "missing_owner_tag_is_rejected" {
  command = plan

  variables {
    tags = { Environment = "test" }
  }

  expect_failures = [var.tags]
}

# To see what a failure looks like, uncomment this block and run `make test-unit`.
# It expects versioning to be suspended, which the module never does.
#
# run "deliberately_failing_example" {
#   command = plan
#
#   assert {
#     condition     = aws_s3_bucket_versioning.this.versioning_configuration[0].status == "Suspended"
#     error_message = "Expected failure: the module always enables versioning."
#   }
# }
