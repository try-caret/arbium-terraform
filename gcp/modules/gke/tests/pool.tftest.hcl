# Pure mocked plans: no credentials or API calls. The general pool's autoscaling limits are per zone by default
# and for the whole pool when general_node_total_min_size and general_node_total_max_size are set.
mock_provider "google" {}
mock_provider "google-beta" {}

variables {
  project_id                    = "gke-test"
  region                        = "us-east1"
  name_prefix                   = "t"
  environment                   = "ci"
  network_id                    = "projects/gke-test/global/networks/net"
  subnet_id                     = "projects/gke-test/regions/us-east1/subnetworks/sub"
  pods_secondary_range_name     = "pods"
  services_secondary_range_name = "services"
}

run "per_zone_default" {
  command = plan
  assert {
    condition     = google_container_node_pool.general.autoscaling[0].min_node_count == var.general_node_min_size && google_container_node_pool.general.autoscaling[0].max_node_count == var.general_node_max_size
    error_message = "Without totals the pool keeps the per-zone limits."
  }
  assert {
    condition     = google_container_node_pool.general.autoscaling[0].total_min_node_count == null && google_container_node_pool.general.autoscaling[0].total_max_node_count == null
    error_message = "Without totals no whole-pool limit is set (location_policy is computed by the provider when unset, so a plan cannot assert it)."
  }
}

run "total" {
  command = plan
  variables {
    general_node_total_min_size = 2
    general_node_total_max_size = 6
  }
  assert {
    condition = (
      google_container_node_pool.general.autoscaling[0].total_min_node_count == 2 &&
      google_container_node_pool.general.autoscaling[0].total_max_node_count == 6 &&
      google_container_node_pool.general.autoscaling[0].min_node_count == null &&
      google_container_node_pool.general.autoscaling[0].max_node_count == null &&
      google_container_node_pool.general.autoscaling[0].location_policy == "BALANCED"
    )
    error_message = "With totals the pool uses whole-pool limits, no per-zone ones, and BALANCED."
  }
}

run "only_max" {
  command = plan
  variables {
    general_node_total_max_size = 6
  }
  expect_failures = [google_container_node_pool.general]
}

run "only_min" {
  command = plan
  variables {
    general_node_total_min_size = 2
  }
  expect_failures = [google_container_node_pool.general]
}

run "min_over_max" {
  command = plan
  variables {
    general_node_total_min_size = 7
    general_node_total_max_size = 6
  }
  expect_failures = [google_container_node_pool.general]
}

run "negative_min" {
  command = plan
  variables {
    general_node_total_min_size = -1
    general_node_total_max_size = 6
  }
  expect_failures = [var.general_node_total_min_size]
}

run "zero_max" {
  command = plan
  variables {
    general_node_total_min_size = 0
    general_node_total_max_size = 0
  }
  expect_failures = [var.general_node_total_max_size]
}
