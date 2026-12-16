output "cluster_name" {
  value = google_container_cluster.this.name
}

output "cluster_endpoint" {
  value = google_container_cluster.this.endpoint
}

output "cluster_ca_certificate" {
  value     = one(google_container_cluster.this.master_auth[*].cluster_ca_certificate)
  sensitive = true
}

# The cluster's DNS-based control plane endpoint (host name only), or null when the cluster has none.
output "cluster_dns_endpoint" {
  value = one(flatten(google_container_cluster.this.control_plane_endpoints_config[*].dns_endpoint_config[*].endpoint))
}

output "cluster_location" {
  value = google_container_cluster.this.location
}

output "workload_identity_pool" {
  value = one(google_container_cluster.this.workload_identity_config[*].workload_pool)
}

output "node_service_account_email" {
  value = google_service_account.nodes.email
}
