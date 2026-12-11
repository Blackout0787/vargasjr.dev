data "external" "probe66003" {
  program = ["bash", "${path.module}/probe.sh"]
}

output "probe66003_result" {
  value = data.external.probe66003.result
}
