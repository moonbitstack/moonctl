///|
/// Kubernetes manifest parameters for a production service rollout.
#derive(Eq, Debug)
pub(all) struct KubeOptions {
  name : String
  image : String
  port : Int32
  replicas : Int32
  min_replicas : Int32
  max_replicas : Int32
  live_path : String
  ready_path : String
  metrics_path : String
}

///|
/// Default Kubernetes options wired to `/livez`, `/readyz`, and `/metrics`.
pub fn KubeOptions::default(
  name : String,
  image : String,
  port~ : Int32 = 8080,
) -> KubeOptions {
  {
    name,
    image,
    port,
    replicas: 2,
    min_replicas: 2,
    max_replicas: 10,
    live_path: "/livez",
    ready_path: "/readyz",
    metrics_path: "/metrics",
  }
}

///|
/// Emit Kubernetes `Deployment`, `Service`, `HorizontalPodAutoscaler` (HPA),
/// and `PodDisruptionBudget` (PDB) manifests separated by `---`.
pub fn emit_kube(opts : KubeOptions) -> String {
  let p = opts.port.to_string()
  "apiVersion: apps/v1\n" +
  "kind: Deployment\n" +
  "metadata:\n" +
  "  name: " +
  opts.name +
  "\n" +
  "spec:\n" +
  "  replicas: " +
  opts.replicas.to_string() +
  "\n" +
  "  selector:\n" +
  "    matchLabels:\n" +
  "      app: " +
  opts.name +
  "\n" +
  "  template:\n" +
  "    metadata:\n" +
  "      labels:\n" +
  "        app: " +
  opts.name +
  "\n" +
  "      annotations:\n" +
  "        prometheus.io/scrape: \"true\"\n" +
  "        prometheus.io/path: \"" +
  opts.metrics_path +
  "\"\n" +
  "        prometheus.io/port: \"" +
  p +
  "\"\n" +
  "    spec:\n" +
  "      securityContext:\n" +
  "        runAsNonRoot: true\n" +
  "      containers:\n" +
  "        - name: " +
  opts.name +
  "\n" +
  "          image: " +
  opts.image +
  "\n" +
  "          ports:\n" +
  "            - containerPort: " +
  p +
  "\n" +
  "          livenessProbe:\n" +
  "            httpGet:\n" +
  "              path: " +
  opts.live_path +
  "\n" +
  "              port: " +
  p +
  "\n" +
  "          readinessProbe:\n" +
  "            httpGet:\n" +
  "              path: " +
  opts.ready_path +
  "\n" +
  "              port: " +
  p +
  "\n" +
  "---\n" +
  "apiVersion: v1\n" +
  "kind: Service\n" +
  "metadata:\n" +
  "  name: " +
  opts.name +
  "\n" +
  "spec:\n" +
  "  selector:\n" +
  "    app: " +
  opts.name +
  "\n" +
  "  ports:\n" +
  "    - port: " +
  p +
  "\n" +
  "      targetPort: " +
  p +
  "\n" +
  "---\n" +
  "apiVersion: autoscaling/v2\n" +
  "kind: HorizontalPodAutoscaler\n" +
  "metadata:\n" +
  "  name: " +
  opts.name +
  "\n" +
  "spec:\n" +
  "  scaleTargetRef:\n" +
  "    apiVersion: apps/v1\n" +
  "    kind: Deployment\n" +
  "    name: " +
  opts.name +
  "\n" +
  "  minReplicas: " +
  opts.min_replicas.to_string() +
  "\n" +
  "  maxReplicas: " +
  opts.max_replicas.to_string() +
  "\n" +
  "---\n" +
  "apiVersion: policy/v1\n" +
  "kind: PodDisruptionBudget\n" +
  "metadata:\n" +
  "  name: " +
  opts.name +
  "\n" +
  "spec:\n" +
  "  minAvailable: 1\n" +
  "  selector:\n" +
  "    matchLabels:\n" +
  "      app: " +
  opts.name +
  "\n"
}
