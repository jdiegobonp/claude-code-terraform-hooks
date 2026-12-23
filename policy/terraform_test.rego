package main

import rego.v1

test_tagged_bucket_passes if {
	count(deny) == 0 with input as {"resource": {"aws_s3_bucket": {"a": {"tags": {"Environment": "dev", "Owner": "x"}}}}}
}

test_variable_tags_pass if {
	count(deny) == 0 with input as {"resource": {"aws_s3_bucket": {"a": {"tags": "${var.tags}"}}}}
}

test_bucket_without_tags_fails if {
	count(deny) == 1 with input as {"resource": {"aws_s3_bucket": {"a": {"bucket": "x"}}}}
}

test_missing_owner_fails if {
	count(deny) == 1 with input as {"resource": {"aws_s3_bucket": {"a": [{"tags": {"Environment": "dev"}}]}}}
}

test_allowed_region_passes if {
	count(deny) == 0 with input as {"provider": {"aws": {"region": "us-east-1"}}}
}

test_disallowed_region_fails if {
	count(deny) == 1 with input as {"provider": {"aws": {"region": "eu-south-1"}}}
}

test_plan_missing_tag_fails if {
	count(deny) == 1 with input as {"resource_changes": [{
		"address": "aws_s3_bucket.a",
		"type": "aws_s3_bucket",
		"change": {"actions": ["create"], "after": {"tags": {"Owner": "x"}}},
	}]}
}

test_plan_disallowed_region_fails if {
	count(deny) == 1 with input as {"configuration": {"provider_config": {"aws": {"expressions": {"region": {"constant_value": "eu-south-1"}}}}}}
}
