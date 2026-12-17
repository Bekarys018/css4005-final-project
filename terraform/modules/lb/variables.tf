variable "prefix" { type = string }
variable "nodes" {
  type = map(object({
    zone      = string
    self_link = string
  }))
}
