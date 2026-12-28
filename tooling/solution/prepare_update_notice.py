"""Prepare or validate one manual solution release notice without publishing it."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import NamedTemporaryFile, TemporaryDirectory

from solution_release import CORE_VERSION, VERSION


CONSUMERS = {
    name: name for name in (
        "azd-maester-azureautomation",
        "azd-maester-azuredevops",
        "azd-maester-containerappjob",
        "azd-maester-functionapp",
        "azd-santa",
        "azd-entra-iga",
    )
} | {"azd-myworkid": "myworkid"}
GENERATOR = Path(__file__).resolve().with_name("solution_release.py")
ASSET = "azd-solution-update.json"
STABLE_TAG = re.compile(rf"v{CORE_VERSION}")
OID = re.compile(r"[0-9a-f]{40}")


def offline_env():
    return {key: value for key, value in os.environ.items()
            if not key.startswith(("GIT_", "PYTHON"))} | {
        "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull,
        "GIT_ALLOW_PROTOCOL": "", "GIT_NO_LAZY_FETCH": "1",
        "GIT_NO_REPLACE_OBJECTS": "1", "GIT_OPTIONAL_LOCKS": "0",
        "GIT_TERMINAL_PROMPT": "0",
    }


def run(args, cwd, env):
    result = subprocess.run(args, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                            capture_output=True, timeout=60)
    if result.returncode:
        detail = result.stderr.decode("utf-8", errors="replace").strip()
        raise ValueError(f"{args[0]} failed: {detail or 'no diagnostic'}")
    return result.stdout


def git(cwd, env, *args):
    return run(("git", *args), cwd, env)


def read_tags(source, env):
    rows = git(source, env, "for-each-ref", "--format=%(refname:strip=2) %(objectname)",
               "refs/tags").decode().splitlines()
    return dict(row.split(" ", 1) for row in rows)


def stable_tags(tags):
    return {name: oid for name, oid in tags.items() if STABLE_TAG.fullmatch(name)}


def source_objects(source, consumer, env):
    bare = git(source, env, "rev-parse", "--is-bare-repository").strip() == b"true"
    selector = "--absolute-git-dir" if bare else "--show-toplevel"
    top = Path(os.fsdecode(git(source, env, "rev-parse", selector).rstrip(b"\r\n"))).resolve()
    if top != source or git(source, env, "rev-parse", "--is-shallow-repository").strip() != b"false":
        raise ValueError("Use the root of a complete local source clone.")
    origin = git(source, env, "config", "--local", "--no-includes", "--get-all", "remote.origin.url")
    slug = f"nathanmcnulty/{consumer}"
    canonical = (f"https://github.com/{slug}", f"git@github.com:{slug}", f"ssh://git@github.com/{slug}")
    if origin.decode().strip().removesuffix(".git") not in canonical:
        raise ValueError("Source origin must identify the selected canonical consumer.")
    objects = git(source, env, "rev-parse", "--path-format=absolute", "--git-path", "objects")
    path = Path(os.fsdecode(objects.rstrip(b"\r\n"))).resolve(strict=True).as_posix()
    if "\n" in path or "\r" in path:
        raise ValueError("Unsupported Git object directory path.")
    return path


def read_commit(source, env, tag, oid):
    if git(source, env, "cat-file", "-t", oid).strip() != b"tag":
        raise ValueError("The release ref must be an annotated tag.")
    headers = git(source, env, "cat-file", "tag", oid).splitlines()[:3]
    if (len(headers) != 3 or not headers[0].startswith(b"object ") or headers[1] != b"type commit"
            or headers[2] != f"tag {tag}".encode()):
        raise ValueError("The reviewed annotated tag must name this version and target a commit directly.")
    commit = headers[0].removeprefix(b"object ").decode()
    if not OID.fullmatch(commit) or git(source, env, "cat-file", "-t", commit).strip() != b"commit":
        raise ValueError("The reviewed tag's commit is unavailable.")
    return commit


def check_template(data, consumer, version):
    lines = data.decode("utf-8-sig").splitlines()
    starts = [i for i, line in enumerate(lines) if line.rstrip() == "metadata:"]
    if len(starts) != 1:
        raise ValueError("Expected one metadata block in the tagged azure.yaml.")
    templates = []
    for line in lines[starts[0] + 1:]:
        if not line or line.lstrip().startswith("#"):
            continue
        if not line[0].isspace():
            break
        if line.startswith("  template:"):
            templates.append(line.split(":", 1)[1].strip())
    identity = CONSUMERS[consumer]
    expected = {f"{identity}@{version}", f"nathanmcnulty/{identity}@{version}"}
    if len(templates) != 1 or templates[0] not in expected:
        raise ValueError("Tagged metadata.template must match the selected consumer and tag version.")


def generate(objects, tags, tag, tag_object, commit, env):
    # Give the trusted generator a frozen tag set and detached HEAD without checking out code.
    with TemporaryDirectory(prefix="azd-notice-") as directory:
        view = Path(directory)
        git(view, env, "init", "--quiet", "--bare", "--template=")
        (view / "objects/info").mkdir(exist_ok=True)
        (view / "objects/info/alternates").write_bytes(os.fsencode(objects) + b"\n")
        (view / "HEAD").write_bytes(f"{commit}\n".encode())
        (view / "packed-refs").write_bytes("".join(
            f"{oid} refs/tags/{name}\n" for name, oid in sorted(tags.items())
        ).encode())
        output = run((sys.executable, "-I", "-B", "-X", "utf8", str(GENERATOR),
                      "--from-tag", tag, commit, tag_object), view, env)
        return output.replace(b"\r\n", b"\n")


def stage(asset, data):
    # Close the completed file before linking it, including on Windows. An existing
    # destination, including a symlink, makes the link fail without replacing it.
    pending = NamedTemporaryFile(dir=asset.parent, prefix=".azd-notice-", delete=False)
    path = Path(pending.name)
    try:
        with pending:
            pending.write(data)
        os.link(path, asset)
    except FileExistsError as error:
        raise ValueError("The staging directory already contains a notice.") from error
    finally:
        path.unlink(missing_ok=True)


def execute(args):
    env = offline_env()
    source = args.source.resolve(strict=True)
    staging = args.staging_dir.resolve(strict=True)
    if not source.is_dir() or not staging.is_dir() or staging.is_relative_to(source):
        raise ValueError("Use an existing staging directory outside the source clone.")
    if not re.fullmatch(rf"v{VERSION}", args.tag) or not OID.fullmatch(args.tag_object):
        raise ValueError("Supply a v-prefixed release version and the full reviewed tag object ID.")
    objects = source_objects(source, args.consumer, env)
    tags = read_tags(source, env)
    if tags.get(args.tag) != args.tag_object:
        raise ValueError("The local tag does not match the reviewed tag object ID.")
    commit = read_commit(source, env, args.tag, args.tag_object)
    asset = staging / ASSET
    if not STABLE_TAG.fullmatch(args.tag):
        if os.path.lexists(asset):
            raise ValueError("Prereleases have no notice; the staging directory already contains a notice.")
        print(f"Skipped prerelease {args.tag}; no notice staged.")
        return
    check_template(git(source, env, "show", f"{commit}:azure.yaml"), args.consumer, args.tag[1:])
    tagged = git(source, env, "show", f"{commit}:scripts/solution_release.py")
    if tagged.replace(b"\r\n", b"\n") != GENERATOR.read_bytes().replace(b"\r\n", b"\n"):
        raise ValueError("The tagged consumer generator differs from the canonical Reference generator.")
    frozen = stable_tags(tags)
    notice = generate(objects, frozen, args.tag, args.tag_object, commit, env)
    if not notice:
        raise ValueError("The stable release tag must opt in with an Azd-Impact trailer.")
    if stable_tags(read_tags(source, env)) != frozen:
        raise ValueError("Local stable tags changed during preparation; no file was written.")
    if args.action == "prepare":
        stage(asset, notice)
    elif asset.is_symlink() or not asset.is_file() or asset.read_bytes() != notice:
        raise ValueError("The staged notice does not match the reviewed release inputs.")
    action = "Prepared" if args.action == "prepare" else "Validated"
    print(f"{action} {ASSET} for {args.consumer} {args.tag} ({commit}).")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("prepare", "validate"))
    parser.add_argument("--consumer", required=True, choices=sorted(CONSUMERS))
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--tag-object", required=True, help="full independently reviewed annotated tag object ID")
    parser.add_argument("--staging-dir", required=True, type=Path)
    try:
        execute(parser.parse_args())
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"Solution update notice: {error}\n")


if __name__ == "__main__":
    main()
