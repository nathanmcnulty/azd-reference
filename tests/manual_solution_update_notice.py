"""Exercise the staging command against local Git release fixtures."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

TOOL = Path(__file__).resolve().parents[1] / "tooling/solution/prepare_update_notice.py"
CANONICAL = TOOL.with_name("solution_release.py")
CONSUMERS = (
    "azd-maester-azureautomation", "azd-maester-azuredevops",
    "azd-maester-containerappjob", "azd-maester-functionapp",
    "azd-santa", "azd-entra-iga", "azd-myworkid",
)


class ManualSolutionUpdateNotice(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory(prefix="azd-notice-tests-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.source = self.root / "trusted source"
        self.staging = self.root / "stage"
        self.staging.mkdir()
        self.asset = self.staging / "azd-solution-update.json"
        self.env = os.environ | {
            "GIT_AUTHOR_NAME": "Fixture", "GIT_AUTHOR_EMAIL": "fixture@example.invalid",
            "GIT_COMMITTER_NAME": "Fixture", "GIT_COMMITTER_EMAIL": "fixture@example.invalid",
            "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull,
        }

    def git(self, *args, cwd=None):
        proc = subprocess.run(("git", *args), cwd=cwd or self.source, env=self.env,
                              capture_output=True, text=True, timeout=30)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        return proc.stdout.strip()

    def commit(self, template, version):
        (self.source / "azure.yaml").write_text(
            f"name: fixture\nmetadata:\n  template: {template}@{version}\ninfra:\n  provider: bicep\n",
            encoding="utf-8")
        self.git("add", "--", ".")
        self.git("-c", "commit.gpgsign=false", "commit", "-qm", version)

    def tag(self, tag, impact="both", *flags):
        args = ["tag", "--no-sign", "-a", *flags, tag, "-m", "Review the fixture migration."]
        if impact:
            args.extend(("-m", f"Azd-Impact: {impact}"))
        self.git(*args)
        return self.git("rev-parse", f"refs/tags/{tag}")

    def fixture(self, consumer="azd-santa", *, version="0.2.0", impact="both", tag="v0.2.0",
                template=None, generator=None):
        self.source.mkdir()
        self.git("init", "-q", "--template=")
        self.git("remote", "add", "origin", f"https://github.com/nathanmcnulty/{consumer}.git")
        identity = template or ("myworkid" if consumer == "azd-myworkid" else consumer)
        (self.source / "scripts").mkdir()
        if generator is None:
            shutil.copyfile(CANONICAL, self.source / "scripts/solution_release.py")
        else:
            (self.source / "scripts/solution_release.py").write_bytes(generator.encode("utf-8"))
        self.commit(identity, "0.1.0")
        self.git("tag", "--no-sign", "v0.1.0")
        self.commit(identity, version)
        oid = self.tag(tag, impact)
        return oid

    def invoke(self, oid, *, consumer="azd-santa", tag="v0.2.0", action="prepare", staging=None):
        return subprocess.run(
            (sys.executable, "-B", str(TOOL), action, "--consumer", consumer,
             "--source", str(self.source), "--tag", tag, "--tag-object", oid,
             "--staging-dir", str(staging or self.staging)),
            cwd=self.root, env=self.env, capture_output=True, text=True, timeout=60,
        )

    def succeeds(self, result):
        self.assertEqual(result.returncode, 0, result.stderr)

    def fails(self, result, detail):
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(detail, result.stderr)

    def test_all_seven_consumers_use_committed_tagged_source(self):
        for consumer in CONSUMERS:
            with self.subTest(consumer=consumer):
                self.source = self.root / consumer
                oid = self.fixture(consumer)
                # Current HEAD and local scripts may differ from the approved tag.
                before_tag = self.git("rev-parse", "HEAD")
                self.commit("other-project", "0.3.0")
                marker = self.source / "script-ran"
                (self.source / "scripts/solution_release.py").write_text(
                    f"from pathlib import Path\nPath({str(marker)!r}).touch()\n", encoding="utf-8")
                status = self.git("status", "--porcelain")
                head = self.git("rev-parse", "HEAD")
                result = self.invoke(oid, consumer=consumer)
                self.succeeds(result)
                self.assertIn(before_tag, result.stdout)
                self.assertEqual(self.git("rev-parse", "HEAD"), head)
                self.assertEqual(self.git("status", "--porcelain"), status)
                self.assertFalse(marker.exists())
                staged = self.asset.read_bytes()
                self.assertTrue(staged.endswith(b"\n"))
                self.assertNotIn(b"\r", staged)
                notice = json.loads(staged)
                self.assertEqual(notice, {"schemaVersion": 1, "version": "0.2.0", "transitions": [{
                    "from": "0.1.0", "breaking": False, "permissionsChanged": True,
                    "configurationChanged": True, "notes": "Review the fixture migration.",
                }]})
                self.succeeds(self.invoke(oid, consumer=consumer, action="validate"))
                self.asset.unlink()

    def test_refuses_overwrite_and_stale_notice(self):
        oid = self.fixture()
        self.asset.write_bytes(b"old notice")
        self.fails(self.invoke(oid), "already contains a notice")
        self.assertEqual(self.asset.read_bytes(), b"old notice")
        self.fails(self.invoke(oid, action="validate"), "does not match")
        self.assertEqual(list(self.staging.iterdir()), [self.asset])

    def test_rejects_retargeted_or_lightweight_tag(self):
        oid = self.fixture()
        new = self.tag("v0.2.0", "configuration", "-f")
        self.assertNotEqual(new, oid)
        self.fails(self.invoke(oid), "does not match the reviewed tag")
        self.fails(self.invoke(self.git("rev-parse", "refs/tags/v0.1.0"), tag="v0.1.0"),
                   "must be an annotated tag")
        self.assertFalse(self.asset.exists())

    def test_supports_bare_sources_and_requires_complete_history(self):
        oid = self.fixture()
        bare = self.root / "local bare clone"
        self.git("clone", "--quiet", "--bare", str(self.source), str(bare), cwd=self.root)
        self.git("remote", "set-url", "origin", "git@github.com:nathanmcnulty/azd-santa.git", cwd=bare)
        shallow = self.root / "shallow"
        self.git("clone", "--quiet", "--depth", "1", self.source.as_uri(), str(shallow), cwd=self.root)
        self.source = shallow
        self.fails(self.invoke(oid), "complete local source clone")
        self.source = bare
        self.succeeds(self.invoke(oid))
        self.succeeds(self.invoke(oid, action="validate"))

    def test_rejects_foreign_or_mismatched_source(self):
        oid = self.fixture(version="0.2.1")
        self.fails(self.invoke(oid), "metadata.template")
        self.git("remote", "set-url", "origin", "https://github.com/example/azd-santa.git")
        self.fails(self.invoke(oid), "canonical consumer")
        self.assertFalse(self.asset.exists())

    def test_rejects_unreviewed_generator_without_running_it(self):
        marker = self.root / "script-ran"
        oid = self.fixture(generator=f"from pathlib import Path\nPath({str(marker)!r}).touch()\n")
        self.fails(self.invoke(oid), "differs from the canonical")
        self.assertFalse(marker.exists())
        self.assertFalse(self.asset.exists())

    def test_accepts_only_line_ending_differences_in_generator(self):
        with CANONICAL.open(encoding="utf-8") as generator:
            canonical = generator.read()
        oid = self.fixture(generator=canonical.replace("\n", "\r\n"))
        self.succeeds(self.invoke(oid))

    def test_requires_annotation_opt_in(self):
        oid = self.fixture(impact=None)
        self.fails(self.invoke(oid), "Azd-Impact")
        self.assertFalse(self.asset.exists())

    def test_skips_prerelease_but_refuses_stale_asset(self):
        tag = "v0.2.0-rc.1"
        oid = self.fixture(version="0.2.0", tag=tag)
        result = self.invoke(oid, tag=tag)
        self.succeeds(result)
        self.assertIn("Skipped prerelease", result.stdout)
        self.assertFalse(self.asset.exists())
        self.asset.write_bytes(b"old notice")
        self.fails(self.invoke(oid, tag=tag, action="validate"), "already contains")
        self.assertEqual(self.asset.read_bytes(), b"old notice")

    def test_refuses_staging_inside_source(self):
        oid = self.fixture()
        self.fails(self.invoke(oid, staging=self.source), "outside the source clone")
        self.assertFalse((self.source / self.asset.name).exists())


if __name__ == "__main__":
    unittest.main()
