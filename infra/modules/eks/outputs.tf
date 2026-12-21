output "cluster_name" { value = aws_eks_cluster.retail.name }
output "cluster_endpoint" { value = aws_eks_cluster.retail.endpoint }
output "oidc_issuer_url" { value = aws_eks_cluster.retail.identity[0].oidc[0].issuer }
output "cluster_role_name" { value = aws_iam_role.cluster.name }
output "cluster_role_permissions_boundary" { value = aws_iam_role.cluster.permissions_boundary }
output "node_role_name" { value = aws_iam_role.nodes.name }
output "node_role_permissions_boundary" { value = aws_iam_role.nodes.permissions_boundary }
output "node_groups" {
  value = {
    for key, group in aws_eks_node_group.role : key => {
      node_group_name = group.node_group_name
      desired_size    = group.scaling_config[0].desired_size
      max_size        = group.scaling_config[0].max_size
    }
  }
}
output "launch_templates" {
  value = { for key, tpl in aws_launch_template.nodes : key => { instance_type = tpl.instance_type } }
}
output "asg_discovery_tag_keys" { value = keys(aws_autoscaling_group_tag.discovery) }
output "asg_enabled_tag_keys" { value = keys(aws_autoscaling_group_tag.enabled) }
output "cni_configuration_values" { value = aws_eks_addon.cni.configuration_values }
