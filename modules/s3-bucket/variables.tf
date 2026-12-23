variable "bucket_name" {
  description = "Globally unique bucket name."
  type        = string
}

variable "tags" {
  description = "Tags for the bucket. Environment and Owner are mandatory."
  type        = map(string)

  validation {
    condition = alltrue([
      for key in ["Environment", "Owner"] : try(length(trimspace(var.tags[key])) > 0, false)
    ])
    error_message = "tags must include non-empty Environment and Owner."
  }
}
