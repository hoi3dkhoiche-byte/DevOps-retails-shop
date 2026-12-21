#!/usr/bin/env python3
"""Single-source-of-truth project configuration loaded from project.yaml (stdlib only)."""
from pathlib import Path
import os
import re

_HERE = Path(__file__).resolve().parent
DEFAULT_CONFIG_PATH = _HERE.parent / "project.yaml"
if not DEFAULT_CONFIG_PATH.is_file() and (_HERE / "project.yaml").is_file():
    DEFAULT_CONFIG_PATH = _HERE / "project.yaml"

SCALAR_KEYS = (
    "project",
    "aws_region",
    "cluster_name",
    "state_bucket",
    "state_key",
    "source_repo",
    "gitops_repo",
    "image_registry",
    "image_repo_prefix",
)
REQUIRED_KEYS = set(SCALAR_KEYS) | {"services"}


def _unquote(value):
    text = value.strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in {"'", '"'}:
        return text[1:-1]
    return text


def _parse_simple_yaml(text):
    data = {}
    current_list_key = None
    for line_no, raw_line in enumerate(text.splitlines(), 1):
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped.startswith("- "):
            if current_list_key is None:
                raise ValueError(f"Unexpected list item at line {line_no}")
            item = _unquote(stripped[2:].split(" #", 1)[0])
            if not item:
                raise ValueError(f"Empty list item at line {line_no}")
            data[current_list_key].append(item)
            continue
        if ":" not in stripped:
            raise ValueError(f"Malformed project.yaml entry at line {line_no}")
        key, rest = stripped.split(":", 1)
        key = key.strip()
        if not key:
            raise ValueError(f"Empty key at line {line_no}")
        if key in data:
            raise ValueError(f"Duplicate key in project.yaml: {key}")
        value = rest.split(" #", 1)[0].strip()
        if not value:
            data[key] = []
            current_list_key = key
        else:
            data[key] = _unquote(value)
            current_list_key = None
    return data


def _validate(config):
    if not isinstance(config, dict):
        raise ValueError("project.yaml must define a key/value mapping")
    keys = set(config)
    missing = sorted(REQUIRED_KEYS - keys)
    extra = sorted(keys - REQUIRED_KEYS)
    if missing:
        raise ValueError("Missing required project.yaml keys: " + ", ".join(missing))
    if extra:
        raise ValueError("Unknown project.yaml keys: " + ", ".join(extra))
    for key in SCALAR_KEYS:
        if not isinstance(config[key], str) or not config[key]:
            raise ValueError(f"project.yaml key {key} must be a non-empty string")
    if re.fullmatch(r"[a-z][a-z0-9-]{1,30}[a-z0-9]", config["project"]) is None:
        raise ValueError("Invalid project name in project.yaml")
    if re.fullmatch(r"[a-z]{2}-[a-z]+-[0-9]", config["aws_region"]) is None:
        raise ValueError("Invalid aws_region in project.yaml")
    if re.fullmatch(r"[a-z][a-z0-9-]{2,62}", config["cluster_name"]) is None:
        raise ValueError("Invalid cluster_name in project.yaml")
    bucket = config["state_bucket"]
    if (re.fullmatch(r"[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]", bucket) is None
            or ".." in bucket or re.fullmatch(r"[0-9]+(?:\.[0-9]+){3}", bucket) is not None):
        raise ValueError("Invalid state_bucket in project.yaml")
    state_key = config["state_key"]
    if state_key.startswith("/") or ".." in state_key.split("/"):
        raise ValueError("Invalid state_key in project.yaml")
    for repo_key in ("source_repo", "gitops_repo"):
        if re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", config[repo_key]) is None:
            raise ValueError(f"Invalid {repo_key} in project.yaml (expected owner/repo)")
    if re.fullmatch(r"[a-z0-9.-]+/[a-z0-9_.-]+", config["image_registry"]) is None:
        raise ValueError("Invalid image_registry in project.yaml")
    if re.fullmatch(r"[a-z0-9][a-z0-9._-]*", config["image_repo_prefix"]) is None:
        raise ValueError("Invalid image_repo_prefix in project.yaml")
    services = config["services"]
    if (not isinstance(services, list) or not services
            or any(not isinstance(item, str) or re.fullmatch(r"[a-z][a-z0-9-]*", item) is None for item in services)
            or len(set(services)) != len(services)):
        raise ValueError("project.yaml services must be a non-empty list of unique service names")
    return config


def load_project_config(path=None):
    """Load and validate project.yaml from path, PROJECT_CONFIG env var, or repo root."""
    if path is None:
        env_path = os.environ.get("PROJECT_CONFIG")
        target = Path(env_path) if env_path else DEFAULT_CONFIG_PATH
    else:
        target = Path(path)
    text = target.read_text(encoding="utf-8-sig")
    return _validate(_parse_simple_yaml(text))


def service_repositories(config=None):
    """Return mapping of service name to immutable image repository path."""
    cfg = _CONFIG if config is None else config
    base = f"{cfg['image_registry']}/{cfg['image_repo_prefix']}"
    return {name: base + ("" if name == "ui" else f"-{name}") for name in cfg["services"]}


def availability_zones(region=None):
    """Return the three regional availability zones (a, b, c)."""
    target = AWS_REGION if region is None else region
    return tuple(f"{target}{suffix}" for suffix in ("a", "b", "c"))


_CONFIG = load_project_config()
PROJECT = _CONFIG["project"]
AWS_REGION = _CONFIG["aws_region"]
CLUSTER_NAME = _CONFIG["cluster_name"]
STATE_BUCKET = _CONFIG["state_bucket"]
STATE_KEY = _CONFIG["state_key"]
SOURCE_REPO = _CONFIG["source_repo"]
GITOPS_REPO = _CONFIG["gitops_repo"]
IMAGE_REGISTRY = _CONFIG["image_registry"]
IMAGE_REPO_PREFIX = _CONFIG["image_repo_prefix"]
SERVICES = tuple(_CONFIG["services"])
