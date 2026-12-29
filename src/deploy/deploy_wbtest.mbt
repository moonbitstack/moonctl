///|
test "deploy emits dockerfile, compose, and kube hpa/pdb" {
  let df = emit_dockerfile("orders", port=8090)
  assert_true(df.contains("USER app"))
  assert_true(df.contains("EXPOSE 8090"))
  let compose = emit_compose(ComposeOptions::default("orders", port=8090))
  assert_true(compose.contains("postgres:"))
  assert_true(compose.contains("redis:"))
  assert_true(compose.contains("otel:"))
  let kube = emit_kube(KubeOptions::default("orders", "ghcr.io/acme/orders:1"))
  assert_true(kube.contains("kind: Deployment"))
  assert_true(kube.contains("kind: HorizontalPodAutoscaler"))
  assert_true(kube.contains("kind: PodDisruptionBudget"))
  assert_true(kube.contains("/livez"))
  assert_true(kube.contains("/readyz"))
}
