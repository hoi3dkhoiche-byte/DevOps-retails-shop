"""Profiles must preserve tested releases and fit the selected management node."""
import copy
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch

import yaml

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import validate
import prepare
from platform_budget import rendered_pods, validate_budget
from profiles import deployment_profile, platform_charts, production_enabled, values_files


def container(name="controller", cpu="100m", memory="64Mi", limit="128Mi"):
    return {"name": name, "resources": {"requests": {"cpu": cpu, "memory": memory},
                                         "limits": {"cpu": "2000m", "memory": limit}}}


def workload(containers):
    return {"kind": "Deployment", "metadata": {"name": "budget-fixture"}, "spec": {
        "replicas": 1, "template": {"spec": {"nodeSelector": {"workload": "management"}, "containers": containers}}}}


class ProfileTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name)

    def test_legacy_profile_retains_full_platform_and_lab_omits_optional_children(self):
        self.assertEqual(deployment_profile({}), "architecture")
        self.assertTrue(production_enabled({}))
        self.assertTrue(production_enabled({"production": {}}))
        self.assertTrue(production_enabled({"production": {"enabled": True}}))
        self.assertFalse(production_enabled({"production": {"enabled": False}}))
        self.assertEqual(len(platform_charts({})), 9)
        self.assertEqual(set(platform_charts({"deploymentProfile": "lab"})),
                         {"argo-rollouts", "aws-load-balancer-controller", "external-secrets", "metrics-server", "kube-prometheus-stack"})

    def test_both_profile_graphs_render_with_their_exact_overlays(self):
        for profile, prod_enabled in (("lab", True), ("architecture", True), ("lab", False)):
            with self.subTest(profile=profile, prod_enabled=prod_enabled):
                validate.validate_profile_graph(profile, self.directory, prod_enabled=prod_enabled)

    def test_unknown_or_boolean_profiles_cannot_change_the_resource_graph(self):
        for value in ("small", False, None, 1, {}):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "deploymentProfile"):
                deployment_profile({"deploymentProfile": value})
        for value in (False, None, "true", 1, {"enabled": "false"}, {"enabled": 1}, {"enabled": None}):
            with self.subTest(production=value), self.assertRaisesRegex(ValueError, "production"):
                production_enabled({"production": value})
        config = validate.offline_target_config()
        config["deploymentProfile"] = "small"
        path = self.directory / "bad.json"
        path.write_text(json.dumps(config), encoding="utf-8")
        for chart in validate.LOCAL_CHARTS:
            with self.subTest(chart=chart):
                values = [path] + ([ROOT / "versions.yaml"] if chart == "bootstrap" else [])
                validate.render(ROOT / chart, values, expect_failure=True)
        for bad_prod in ("false", {"enabled": "false"}):
            bad_config = validate.offline_target_config("lab")
            bad_config["production"] = bad_prod
            bad_path = self.directory / "bad-prod.json"
            bad_path.write_text(json.dumps(bad_config), encoding="utf-8")
            for chart in validate.LOCAL_CHARTS:
                with self.subTest(production=bad_prod, chart=chart):
                    values = [bad_path] + ([ROOT / "versions.yaml"] if chart == "bootstrap" else [])
                    error = validate.render(ROOT / chart, values, expect_failure=True)
                    self.assertIn("production.enabled must be a boolean", error)

    def test_disabled_production_refuses_enabled_production_workloads(self):
        for profile in ("lab", "architecture"):
            config = validate.offline_target_config(profile, prod_enabled=False)
            config.update(environment="prod", release={"enabled": True})
            path = self.directory / f"prod-disabled-{profile}.json"
            path.write_text(json.dumps(config), encoding="utf-8")
            with self.subTest(profile=profile):
                error = validate.render(ROOT / "applications", [path], expect_failure=True)
                self.assertIn("Production workloads require production.enabled=true", error)

    def test_lab_with_production_enabled_renders_retail_prod_cleanly(self):
        config = validate.offline_target_config("lab", prod_enabled=True)
        target = self.directory / "lab-prod-target.json"
        target.write_text(json.dumps(config), encoding="utf-8")
        release_data = {
            "release": {"enabled": True, "source_commit": "a" * 40,
                        "backend_profile": "mysql-redis-opensearch"},
            "images": {service: {"repository": "docker.io/hmannnguye/devops-retails-shop" +
                                  ("" if service == "ui" else "-" + service), "digest": "sha256:" + "b" * 64}
                       for service in validate.SERVICES},
        }
        release = self.directory / "release.json"
        release.write_text(json.dumps(release_data), encoding="utf-8")
        docs = validate.render(ROOT / "applications", [target, release], {"environment": "prod"})
        validate.validate_service_applications(docs, "prod", release_data)
        ingress = validate.validate_ingress(docs, "prod", config)
        self.assertEqual(ingress["metadata"]["annotations"]["alb.ingress.kubernetes.io/group.name"], "retail-prod")
        apps = {document["metadata"]["name"].removeprefix("retail-prod-"): document
                for document in docs if document["kind"] == "Application"}
        for service, app in apps.items():
            self.assertNotIn("automated", app["spec"]["syncPolicy"])
            self.assertEqual(app["spec"]["sources"][0]["helm"]["valueFiles"],
                             [f"$values/environments/prod/{service}.yaml"])
            values = yaml.safe_load((ROOT / "environments/prod" / f"{service}.yaml").read_text(encoding="utf-8"))
            terms = values["affinity"]["nodeAffinity"]["requiredDuringSchedulingIgnoredDuringExecution"]["nodeSelectorTerms"]
            self.assertTrue(any({"key": "workload", "operator": "In", "values": ["prod"]} in term["matchExpressions"]
                                for term in terms))
            self.assertIn({"key": "workload", "operator": "Equal", "value": "prod", "effect": "NoSchedule"},
                          values["tolerations"])
            if service == "ui":
                self.assertTrue(values["rollout"]["enabled"])
                self.assertFalse(values["rollout"]["autoPromotionEnabled"])

    def test_lab_overlay_is_required_and_does_not_mutate_the_shared_values(self):
        with self.assertRaisesRegex(ValueError, "Missing lab"):
            values_files(self.directory, "argo-cd", {"deploymentProfile": "lab"})
        base = (ROOT / "platform/argo-cd.yaml").read_bytes()
        files = values_files(ROOT, "argo-cd", {"deploymentProfile": "lab"})
        self.assertEqual([value.relative_to(ROOT).as_posix() for value in files],
                         ["platform/argo-cd.yaml", "profiles/lab/argo-cd.yaml"])
        self.assertEqual((ROOT / "platform/argo-cd.yaml").read_bytes(), base)

    def test_prepare_imports_optional_profile_without_changing_a_release(self):
        shutil.copytree(ROOT / "platform", self.directory / "platform")
        shutil.copytree(ROOT / "applications/files", self.directory / "applications/files")
        shutil.copy2(ROOT / "config.yaml", self.directory / "config.yaml")
        # Fixture must start disabled regardless of the repo's live profile.
        initial = yaml.safe_load((self.directory / "config.yaml").read_text(encoding="utf-8"))
        initial["deployment"]["enabled"] = False
        (self.directory / "config.yaml").write_text(yaml.safe_dump(initial), encoding="utf-8")
        config = validate.offline_target_config()
        outputs = {source: config[target] for target, source in {
            "accountId": "account_id", "vpcId": "vpc_id", "nodeSecurityGroupId": "node_security_group_id",
            "ordersSecurityGroupId": "orders_security_group_id", "adminCidrs": "admin_cidrs", "roles": "workload_roles",
            "buckets": "buckets", "certificateArn": "certificate_arn"}.items()}
        before = (ROOT / "environments/dev/images.yaml").read_bytes()
        with patch.object(prepare, "ROOT", self.directory):
            self.assertEqual(prepare.prepare(outputs)["deploymentProfile"], "architecture")
            live = yaml.safe_load((self.directory / "config.yaml").read_text(encoding="utf-8"))
            live["deployment"]["enabled"] = True
            (self.directory / "config.yaml").write_text(yaml.safe_dump(live), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "teardown first"):
                prepare.prepare(dict(outputs, deployment_profile="lab"))
            live["deployment"]["enabled"] = False
            (self.directory / "config.yaml").write_text(yaml.safe_dump(live), encoding="utf-8")
            for profile in ("lab", "architecture"):
                native = {key: {"value": value} for key, value in dict(outputs, deployment_profile=profile).items()}
                result = prepare.prepare(native)
                self.assertEqual(result["deploymentProfile"], profile)
                self.assertEqual(result["production"], {"enabled": True})
                self.assertFalse(result["deployment"]["enabled"])
            for enabled in (False, True):
                native = {key: {"value": value} for key, value in dict(
                    outputs, deployment_profile="lab", production_workers_enabled=enabled).items()}
                result = prepare.prepare(native)
                self.assertEqual(result["production"], {"enabled": enabled})
                if not enabled:
                    # Omitting production_workers_enabled preserves the existing setting.
                    preserved = prepare.prepare(dict(outputs, deployment_profile="lab"))
                    self.assertEqual(preserved["production"], {"enabled": False})
            for invalid in ("false", 1, None):
                with self.subTest(production_workers_enabled=invalid), self.assertRaisesRegex(
                        ValueError, "production_workers_enabled"):
                    prepare.prepare(dict(outputs, production_workers_enabled=invalid))
            outputs["deployment_profile"] = "small"
            with self.assertRaisesRegex(ValueError, "deploymentProfile"):
                prepare.prepare(outputs)
        self.assertEqual((ROOT / "environments/dev/images.yaml").read_bytes(), before)

    def test_lab_external_alert_delivery_requires_the_full_profile(self):
        config = validate.offline_target_config("lab")
        config["alerting"] = {"enabled": True}
        with self.assertRaisesRegex(ValueError, "Alertmanager"):
            prepare.validate(config)
        bad_prod = validate.offline_target_config("lab")
        bad_prod["production"] = {"enabled": "true"}
        with self.assertRaisesRegex(ValueError, "production.enabled"):
            prepare.validate(bad_prod)


class CapacityTests(unittest.TestCase):
    def test_unbudgeted_containers_are_rejected(self):
        with self.assertRaisesRegex(ValueError, "Explicit CPU/memory"):
            validate_budget([workload([{"name": "unbounded"}])], "lab")

    def test_native_sidecars_are_counted_during_later_init_containers(self):
        document = workload([container(cpu="50m")])
        native = container("sidecar", cpu="25m")
        native["restartPolicy"] = "Always"
        document["spec"]["template"]["spec"]["initContainers"] = [native, container("init", cpu="500m", memory="128Mi")]
        pod = rendered_pods([document])[0]
        self.assertEqual(pod["requests_cpu"], 525)
        self.assertEqual(pod["requests_memory"], 192 * 1024**2)

    def test_cpu_and_memory_capacity_checks_include_a_rolling_replacement(self):
        with self.assertRaisesRegex(ValueError, "CPU requests"):
            validate_budget([workload([container(cpu="800m")])], "lab")
        with self.assertRaisesRegex(ValueError, "memory limits"):
            validate_budget([workload([container(limit="4Gi")])], "lab")

    def test_full_profile_reserves_system_capacity_and_counts_replacement(self):
        with self.assertRaisesRegex(ValueError, "CPU requests"):
            validate_budget([workload([container(cpu="1600m")])], "architecture")
        with self.assertRaisesRegex(ValueError, "memory requests"):
            validate_budget([workload([container(memory="7Gi", limit="8Gi")])], "architecture")
        document = workload([container(cpu="10m")])
        document["spec"]["replicas"] = 32
        with self.assertRaisesRegex(ValueError, "pod budget"):
            validate_budget([document], "architecture")

    def test_full_profile_reports_limit_oversubscription_without_confusing_requests(self):
        result = validate_budget([workload([container(cpu="100m", memory="1Gi", limit="8Gi")])], "architecture")
        self.assertEqual(result["reserved_for_system_memory_mib"], 4096)
        self.assertTrue(result["memory_limits_oversubscribed_with_replacement"])
        with self.assertRaisesRegex(ValueError, "Unknown"):
            validate_budget([workload([container()])], "invalid")

    def test_prometheus_operator_created_pods_are_counted(self):
        operator = workload([container("operator")])
        operator["spec"]["template"]["spec"]["containers"][0]["args"] = [
            "--config-reloader-cpu-request=10m", "--config-reloader-cpu-limit=100m",
            "--config-reloader-memory-request=32Mi", "--config-reloader-memory-limit=64Mi"]
        prometheus = {"kind": "Prometheus", "metadata": {"name": "metrics"}, "spec": {
            "nodeSelector": {"workload": "management"}, "replicas": 1, "resources": container()["resources"]}}
        pods = rendered_pods([operator, prometheus])
        generated = next(value for value in pods if value["workload"].startswith("Prometheus/"))
        self.assertEqual(generated["requests_cpu"], 110)
        self.assertEqual(generated["limits_memory"], 192 * 1024**2)
        prometheus["spec"].pop("resources")
        with self.assertRaisesRegex(ValueError, "Explicit CPU/memory"):
            rendered_pods([operator, prometheus])


if __name__ == "__main__":
    unittest.main()
