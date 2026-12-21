"""Verify project.yaml single-source-of-truth loading, overrides and validation."""
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import project_config


class ProjectConfigTests(unittest.TestCase):
    def test_default_project_yaml_loads_expected_values(self):
        cfg = project_config.load_project_config()
        self.assertEqual(project_config.PROJECT, "retail-lab")
        self.assertEqual(project_config.AWS_REGION, "ap-southeast-1")
        self.assertEqual(project_config.CLUSTER_NAME, "retail-lab-eks")
        self.assertEqual(project_config.STATE_BUCKET, "manhnguyen1131")
        self.assertEqual(project_config.STATE_KEY, "retail/lab/terraform.tfstate")
        self.assertEqual(project_config.SOURCE_REPO, "hoi3dkhoiche-byte/DevOps-retails-shop")
        self.assertEqual(project_config.GITOPS_REPO, "hoi3dkhoiche-byte/DevOps-retails-shop-gitops")
        self.assertEqual(project_config.IMAGE_REGISTRY, "docker.io/hmannnguye")
        self.assertEqual(project_config.IMAGE_REPO_PREFIX, "devops-retails-shop")
        self.assertEqual(project_config.SERVICES, ("ui", "catalog", "cart", "checkout", "orders"))
        self.assertEqual(cfg["services"], ["ui", "catalog", "cart", "checkout", "orders"])
        self.assertEqual(project_config.service_repositories(), {
            "ui": "docker.io/hmannnguye/devops-retails-shop",
            "catalog": "docker.io/hmannnguye/devops-retails-shop-catalog",
            "cart": "docker.io/hmannnguye/devops-retails-shop-cart",
            "checkout": "docker.io/hmannnguye/devops-retails-shop-checkout",
            "orders": "docker.io/hmannnguye/devops-retails-shop-orders",
        })
        self.assertEqual(project_config.availability_zones(), ("ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c"))

    def test_custom_project_override_switches_project_region_bucket_and_repos(self):
        custom = """# Alternate project deployment
project: acme-shop
aws_region: us-west-2
cluster_name: acme-shop-eks
state_bucket: acme-tfstate-2026
state_key: acme/prod/terraform.tfstate
source_repo: acme-corp/acme-shop
gitops_repo: acme-corp/acme-shop-gitops
image_registry: docker.io/acmecorp
image_repo_prefix: acme-shop
services:
  - ui
  - catalog
  - orders
"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "project.yaml"
            path.write_text(custom, encoding="utf-8")
            cfg = project_config.load_project_config(path)
        self.assertEqual(cfg["project"], "acme-shop")
        self.assertEqual(cfg["aws_region"], "us-west-2")
        self.assertEqual(cfg["state_bucket"], "acme-tfstate-2026")
        self.assertEqual(project_config.service_repositories(cfg), {
            "ui": "docker.io/acmecorp/acme-shop",
            "catalog": "docker.io/acmecorp/acme-shop-catalog",
            "orders": "docker.io/acmecorp/acme-shop-orders",
        })
        self.assertEqual(project_config.availability_zones(cfg["aws_region"]), ("us-west-2a", "us-west-2b", "us-west-2c"))

    def test_invalid_configs_are_rejected(self):
        base = project_config.DEFAULT_CONFIG_PATH.read_text(encoding="utf-8")
        mutations = [
            base.replace("aws_region: ap-southeast-1", "aws_region: invalid-region"),
            base.replace("state_bucket: manhnguyen1131", "state_bucket: INVALID_BUCKET"),
            base.replace("state_key: retail/lab/terraform.tfstate", "state_key: ../escape.tfstate"),
            base.replace("source_repo: hoi3dkhoiche-byte/DevOps-retails-shop", "source_repo: not-a-repo"),
            base.replace("  - orders\n", "  - ui\n"),
            base + "extra_key: nope\n",
            base.replace("project: retail-lab\n", ""),
            base + "project: duplicate\n",
        ]
        with tempfile.TemporaryDirectory() as directory:
            for index, content in enumerate(mutations):
                path = Path(directory) / f"bad-{index}.yaml"
                path.write_text(content, encoding="utf-8")
                with self.subTest(index=index), self.assertRaises(ValueError):
                    project_config.load_project_config(path)


if __name__ == "__main__":
    unittest.main()
