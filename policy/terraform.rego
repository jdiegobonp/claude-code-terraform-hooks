# Two inputs are supported: HCL files (make policy) and plan JSON (make plan-check).
package main

import rego.v1

mandatory_tags := {"Environment", "Owner"}

allowed_regions := {"us-east-1", "us-west-2"}

taggable_types := {"aws_s3_bucket"}

blocks(x) := x if is_array(x)

blocks(x) := [x] if is_object(x)

# --- HCL ---

deny contains msg if {
	some type, name
	body := blocks(input.resource[type][name])[_]
	taggable_types[type]
	not body.tags
	msg := sprintf("%s.%s: set 'tags' with %v", [type, name, sort(mandatory_tags)])
}

deny contains msg if {
	some type, name
	body := blocks(input.resource[type][name])[_]
	taggable_types[type]
	is_object(body.tags)
	some tag in mandatory_tags
	not body.tags[tag]
	msg := sprintf("%s.%s: missing mandatory tag '%s'", [type, name, tag])
}

deny contains msg if {
	body := blocks(input.provider.aws)[_]
	region := body.region
	not startswith(region, "${")
	not allowed_regions[region]
	msg := sprintf("provider aws: region '%s' is not in %v", [region, sort(allowed_regions)])
}

# --- plan JSON ---

deny contains msg if {
	some change in input.resource_changes
	taggable_types[change.type]
	change.change.after != null
	some tag in mandatory_tags
	not has_tag(change.change.after, tag)
	msg := sprintf("%s: missing mandatory tag '%s'", [change.address, tag])
}

has_tag(after, tag) if after.tags[tag]

has_tag(after, tag) if after.tags_all[tag]

deny contains msg if {
	region := input.configuration.provider_config[_].expressions.region.constant_value
	not allowed_regions[region]
	msg := sprintf("provider region '%s' is not in %v", [region, sort(allowed_regions)])
}
