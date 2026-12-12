# Bootstrap once in a private copy with a local backend override, then remove
# that override and migrate to this S3 backend. See aws-s3-state.md.
terraform {
  backend "s3" {
    region       = "ap-south-2"
    encrypt      = true
    use_lockfile = true
  }
}
