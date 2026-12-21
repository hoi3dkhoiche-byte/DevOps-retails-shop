output "terraform_role_arn" { value = aws_iam_role.terraform.arn }
output "workload_roles" { value = { for name, role in aws_iam_role.workload : name => role.arn } }
output "workload_role_names" { value = [for role in aws_iam_role.workload : role.name] }
output "workload_role_boundaries" { value = [for role in aws_iam_role.workload : role.permissions_boundary] }
output "ebs_csi_role_arn" {
  value      = aws_iam_role.workload["ebs-csi"].arn
  depends_on = [aws_iam_role_policy_attachment.ebs]
}
output "eso_argocd_policy" { value = aws_iam_role_policy.eso_argocd.policy }
output "backend_bootstrap_policy" { value = aws_iam_role_policy.backend_bootstrap.policy }
