output "vpc_id" { value = aws_vpc.retail.id }
output "public_subnet_ids" { value = aws_subnet.public[*].id }
output "app_subnet_ids" { value = aws_subnet.app[*].id }
output "data_subnet_ids" { value = aws_subnet.data[*].id }
output "s3_gateway_endpoint_id" { value = aws_vpc_endpoint.s3.id }
output "s3_gateway_endpoint_type" { value = aws_vpc_endpoint.s3.vpc_endpoint_type }
output "s3_gateway_endpoint_service_name" { value = aws_vpc_endpoint.s3.service_name }
output "node_security_group_id" { value = aws_security_group.nodes.id }
output "orders_security_group_id" { value = aws_security_group.orders_pods.id }
output "backend_security_group_ids" { value = { for k, sg in aws_security_group.backends : k => sg.id } }
output "mq_security_group_id" { value = aws_security_group.mq.id }

# Private workers need the complete NAT route and S3 gateway before first bootstrap.
output "worker_subnet_ids" {
  value = aws_subnet.app[*].id
  depends_on = [
    aws_nat_gateway.lab,
    aws_route_table_association.public,
    aws_route_table_association.app,
    aws_vpc_endpoint.s3,
  ]
}
